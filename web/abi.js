/*
 * MyNFT read-only ABI helpers.
 *
 * Zero dependencies and no build step: works in the browser (window.MyNFTAbi) and in Node
 * (require('./abi.js')). Calls are plain JSON-RPC `eth_call`s with hand-decoded return data,
 * so the console works against any EVM node without shipping a web3 library.
 */
(function (root, factory) {
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.MyNFTAbi = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  var SELECTORS = {
    name: '0x06fdde03',
    symbol: '0x95d89b41',
    owner: '0x8da5cb5b',
    maxSupply: '0xd5abeb01',
    hardCap: '0x3a03171c',
    mintPrice: '0x6817c76c',
    saleActive: '0x68428a1b',
    totalMinted: '0xa2309ff8',
    nextTokenId: '0x75794a3c',
    remainingSupply: '0xda0239a6',
    baseURI: '0x6c0360eb',
    totalCost: '0x75d9c0c9',
    balanceOf: '0x70a08231',
    ownerOf: '0x6352211e',
    tokenURI: '0xc87b56dd'
  };

  var CHAINS = {
    '0x1': 'Ethereum Mainnet',
    '0xaa36a7': 'Sepolia',
    '0x4268': 'Holesky',
    '0x2105': 'Base',
    '0x14a34': 'Base Sepolia',
    '0x7a69': 'Anvil / local',
    '0x539': 'Local dev chain'
  };

  function strip0x(value) {
    return String(value || '').replace(/^0x/i, '');
  }

  function wordAt(hex, index) {
    return strip0x(hex).slice(index * 64, index * 64 + 64);
  }

  function decodeUint(hex) {
    var word = wordAt(hex, 0);
    if (word.length !== 64) throw new Error('empty or malformed response (no contract at this address?)');
    return BigInt('0x' + word);
  }

  function decodeBool(hex) {
    return decodeUint(hex) !== BigInt(0);
  }

  function decodeAddress(hex) {
    var word = wordAt(hex, 0);
    if (word.length !== 64) throw new Error('empty or malformed response (no contract at this address?)');
    return '0x' + word.slice(24);
  }

  function decodeString(hex) {
    var body = strip0x(hex);
    if (body.length < 128) throw new Error('empty or malformed response (no contract at this address?)');
    var offset = Number(BigInt('0x' + body.slice(0, 64)));
    var start = offset * 2;
    var length = Number(BigInt('0x' + body.slice(start, start + 64)));
    var data = body.slice(start + 64, start + 64 + length * 2);
    var bytes = [];
    for (var i = 0; i < data.length; i += 2) bytes.push(parseInt(data.slice(i, i + 2), 16));
    return new TextDecoder().decode(new Uint8Array(bytes));
  }

  function encodeUint(value) {
    var amount = BigInt(value);
    if (amount < BigInt(0)) throw new Error('unsigned value expected');
    return amount.toString(16).padStart(64, '0');
  }

  function encodeAddress(address) {
    var body = strip0x(address).toLowerCase();
    if (!/^[0-9a-f]{40}$/.test(body)) throw new Error('invalid address');
    return body.padStart(64, '0');
  }

  function isAddress(value) {
    return /^0x[0-9a-fA-F]{40}$/.test(String(value || '').trim());
  }

  function rpc(rpcUrl, method, params) {
    return fetch(rpcUrl, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: method, params: params })
    }).then(function (response) {
      if (!response.ok) throw new Error('RPC responded HTTP ' + response.status);
      return response.json();
    }).then(function (payload) {
      if (payload && payload.error) throw new Error(payload.error.message || 'RPC error');
      if (!payload || payload.result === undefined || payload.result === null) throw new Error('empty RPC result');
      return payload.result;
    });
  }

  function ethCall(rpcUrl, to, data) {
    return rpc(rpcUrl, 'eth_call', [{ to: to, data: data }, 'latest']);
  }

  /** Runs one read and captures its failure instead of throwing. */
  function read(fn) {
    return Promise.resolve().then(fn).then(function (value) {
      return { ok: true, value: value };
    }, function (error) {
      return { ok: false, error: error && error.message ? error.message : String(error) };
    });
  }

  /**
   * Reads the whole contract state plus chain context.
   * Returns { chainId, chainName, blockNumber, balanceWei, fields: { name: {ok,value|error}, ... } }
   */
  function load(rpcUrl, address) {
    var state = {
      rpcUrl: rpcUrl,
      address: address,
      chainId: null,
      chainName: null,
      blockNumber: null,
      balanceWei: null,
      fields: {}
    };
    return rpc(rpcUrl, 'eth_chainId', []).then(function (chainId) {
      state.chainId = chainId;
      state.chainName = CHAINS[String(chainId).toLowerCase()] || 'chain ' + BigInt(chainId).toString();
      return Promise.all([
        rpc(rpcUrl, 'eth_blockNumber', []),
        rpc(rpcUrl, 'eth_getBalance', [address, 'latest'])
      ]);
    }).then(function (results) {
      state.blockNumber = BigInt(results[0]).toString();
      state.balanceWei = BigInt(results[1]).toString();
      var spec = [
        ['name', SELECTORS.name, decodeString],
        ['symbol', SELECTORS.symbol, decodeString],
        ['owner', SELECTORS.owner, decodeAddress],
        ['maxSupply', SELECTORS.maxSupply, decodeUint],
        ['hardCap', SELECTORS.hardCap, decodeUint],
        ['mintPrice', SELECTORS.mintPrice, decodeUint],
        ['saleActive', SELECTORS.saleActive, decodeBool],
        ['totalMinted', SELECTORS.totalMinted, decodeUint],
        ['nextTokenId', SELECTORS.nextTokenId, decodeUint],
        ['remainingSupply', SELECTORS.remainingSupply, decodeUint],
        ['baseURI', SELECTORS.baseURI, decodeString],
        ['totalCost3', SELECTORS.totalCost + encodeUint(3), decodeUint]
      ];
      return Promise.all(spec.map(function (entry) {
        return read(function () {
          return ethCall(rpcUrl, address, entry[1]).then(entry[2]);
        }).then(function (result) {
          state.fields[entry[0]] = result;
        });
      }));
    }).then(function () {
      return state;
    });
  }

  /** Reads owner + tokenURI for one token id. */
  function readToken(rpcUrl, address, tokenId) {
    var id = encodeUint(tokenId);
    return Promise.all([
      read(function () {
        return ethCall(rpcUrl, address, SELECTORS.ownerOf + id).then(decodeAddress);
      }),
      read(function () {
        return ethCall(rpcUrl, address, SELECTORS.tokenURI + id).then(decodeString);
      })
    ]).then(function (results) {
      return { owner: results[0], tokenURI: results[1] };
    });
  }

  /** totalCost(quantity) for a custom quantity. */
  function readCost(rpcUrl, address, quantity) {
    return read(function () {
      return ethCall(rpcUrl, address, SELECTORS.totalCost + encodeUint(quantity)).then(decodeUint);
    });
  }

  return {
    SELECTORS: SELECTORS,
    CHAINS: CHAINS,
    isAddress: isAddress,
    decodeUint: decodeUint,
    decodeBool: decodeBool,
    decodeAddress: decodeAddress,
    decodeString: decodeString,
    encodeUint: encodeUint,
    encodeAddress: encodeAddress,
    rpc: rpc,
    load: load,
    readToken: readToken,
    readCost: readCost
  };
});
