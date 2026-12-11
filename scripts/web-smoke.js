#!/usr/bin/env node
'use strict';

/*
 * Functional check for web/abi.js — the exact code the browser uses.
 *
 * Deploys MyNFT to a throwaway Anvil chain, then asserts that the reader returns the real
 * on-chain values, that reverts are reported instead of thrown, and that a fresh token is
 * visible after a mint. Also boots server.js and asserts it serves the console with the right
 * content types, security headers, /healthz and no path traversal. Exits non-zero on the first
 * failed expectation.
 */

const { spawn, execFileSync } = require('node:child_process');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const abi = require('../web/abi.js');

const ROOT = path.join(__dirname, '..');
const PORT = 8547;
const RPC = `http://127.0.0.1:${PORT}`;
const ANVIL_KEY = '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80';
const DEPLOYER = '0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266';
const FOUNDRY_BIN = path.join(os.homedir(), '.foundry', 'bin');

const failures = [];

function check(label, actual, expected) {
  const ok = String(actual) === String(expected);
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${label}: ${actual}${ok ? '' : ` (expected ${expected})`}`);
  if (!ok) failures.push(label);
}

function env() {
  const foundryPath = fs.existsSync(FOUNDRY_BIN) ? `${FOUNDRY_BIN}${path.delimiter}${process.env.PATH}` : process.env.PATH;
  return {
    ...process.env,
    PATH: foundryPath,
    PRIVATE_KEY: ANVIL_KEY,
    MAX_SUPPLY: '100',
    MINT_PRICE_WEI: '10000000000000000',
    BASE_URI: 'ipfs://smoke/',
    OPEN_SALE: 'true'
  };
}

const CHILD_ENV = env();

async function waitForRpc(timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      await abi.rpc(RPC, 'eth_chainId', []);
      return;
    } catch {
      await new Promise((resolve) => setTimeout(resolve, 250));
    }
  }
  throw new Error('anvil did not start');
}

function deployedAddress() {
  const file = path.join(ROOT, 'broadcast', 'MyNFT.s.sol', '31337', 'run-latest.json');
  const run = JSON.parse(fs.readFileSync(file, 'utf8'));
  const created = run.transactions.find((tx) => tx.contractAddress);
  if (!created) throw new Error('no contract creation in broadcast log');
  return created.contractAddress;
}

function request(port, rawPath) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, path: rawPath, method: 'GET' }, (res) => {
      let body = '';
      res.setEncoding('utf8');
      res.on('data', (chunk) => { body += chunk; });
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body }));
    });
    req.on('error', reject);
    req.end();
  });
}

async function waitForServer(port, timeoutMs = 10000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await request(port, '/healthz');
      if (res.status === 200) return;
    } catch {
      // not listening yet
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error('static server did not start');
}

/** Verifies the exact server that runs in the deployed container. */
async function checkStaticServer() {
  const port = 3399;
  const server = spawn(process.execPath, [path.join(ROOT, 'server.js')], {
    env: { ...process.env, PORT: String(port) },
    stdio: 'ignore'
  });
  server.on('error', (error) => console.error(`could not start server.js: ${error.message}`));
  const stopServer = () => { try { server.kill('SIGKILL'); } catch { /* already gone */ } };

  try {
    await waitForServer(port);
    console.log(`static server up on http://127.0.0.1:${port}`);

    const page = await request(port, '/');
    check('server / status', page.status, 200);
    check('server / content-type', page.headers['content-type'], 'text/html; charset=utf-8');
    check('server / serves console', page.body.includes('MyNFT Console'), true);
    check('server / loads reader', page.body.includes('abi.js'), true);
    check('server / nosniff', page.headers['x-content-type-options'], 'nosniff');
    check('server / csp keeps rpc open',
      String(page.headers['content-security-policy']).includes('connect-src *'), true);

    const css = await request(port, '/styles.css');
    check('server /styles.css', `${css.status} ${css.headers['content-type']}`,
      '200 text/css; charset=utf-8');

    const js = await request(port, '/abi.js');
    check('server /abi.js', `${js.status} ${js.headers['content-type']}`,
      '200 text/javascript; charset=utf-8');

    const health = await request(port, '/healthz');
    check('server /healthz', health.body.trim(), '{"status":"ok"}');

    const traversal = await request(port, '/..%2Fserver.js');
    check('server blocks traversal', traversal.status, 403);

    const missing = await request(port, '/missing.css');
    check('server 404 for missing asset', missing.status, 404);
  } finally {
    stopServer();
  }
}

(async () => {
  const anvil = spawn('anvil', ['--port', String(PORT), '--silent'], { stdio: 'ignore', env: CHILD_ENV });
  anvil.on('error', (error) => {
    console.error(`could not start anvil (${error.message}). Install Foundry: curl -L https://foundry.paradigm.xyz | bash && foundryup`);
    process.exit(1);
  });
  const stop = () => { try { anvil.kill('SIGKILL'); } catch { /* already gone */ } };
  process.on('exit', stop);

  try {
    await waitForRpc();
    console.log(`anvil up on ${RPC}`);

    execFileSync('make', ['-s', 'deploy-local', `RPC_URL=${RPC}`], {
      cwd: ROOT,
      env: CHILD_ENV,
      stdio: 'pipe'
    });

    const address = deployedAddress();
    console.log(`deployed at ${address}`);

    const state = await abi.load(RPC, address);
    check('chain name', state.chainName, 'Anvil / local');
    check('name', state.fields.name.value, 'AppJet Genesis');
    check('symbol', state.fields.symbol.value, 'AJG');
    check('owner', state.fields.owner.value, DEPLOYER);
    check('maxSupply', state.fields.maxSupply.value, '100');
    check('hardCap', state.fields.hardCap.value, '20000');
    check('mintPrice', state.fields.mintPrice.value, '10000000000000000');
    check('saleActive', state.fields.saleActive.value, 'true');
    check('totalMinted', state.fields.totalMinted.value, '0');
    check('nextTokenId', state.fields.nextTokenId.value, '1');
    check('remainingSupply', state.fields.remainingSupply.value, '100');
    check('baseURI', state.fields.baseURI.value, 'ipfs://smoke/');
    check('totalCost(3)', state.fields.totalCost3.value, '30000000000000000');
    check('balance', state.balanceWei, '0');

    const missingToken = await abi.readToken(RPC, address, 1);
    check('ownerOf(1) reverts cleanly', missingToken.owner.ok === false, true);

    const badTarget = await abi.load(RPC, '0x0000000000000000000000000000000000000001');
    check('non-contract address reports an error', badTarget.fields.name.ok === false, true);

    execFileSync('cast', ['send', address, 'mint(uint256)', '1', '--value', '0.01ether',
      '--private-key', ANVIL_KEY, '--rpc-url', RPC], { env: CHILD_ENV, stdio: 'pipe' });

    const after = await abi.load(RPC, address);
    check('totalMinted after mint', after.fields.totalMinted.value, '1');
    check('remainingSupply after mint', after.fields.remainingSupply.value, '99');
    check('balance after mint', after.balanceWei, '10000000000000000');

    const token = await abi.readToken(RPC, address, 1);
    check('ownerOf(1)', token.owner.value, DEPLOYER);
    check('tokenURI(1)', token.tokenURI.value, 'ipfs://smoke/1');

    const cost = await abi.readCost(RPC, address, 4);
    check('totalCost(4)', cost.value, '40000000000000000');

    await checkStaticServer();

    console.log(failures.length ? `\n${failures.length} check(s) failed` : '\nall reader checks passed');
  } finally {
    stop();
  }

  process.exit(failures.length ? 1 : 0);
})().catch((error) => {
  console.error('smoke failed:', error && error.message ? error.message : error);
  process.exit(1);
});
