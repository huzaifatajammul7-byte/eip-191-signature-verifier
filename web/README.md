# MyNFT Console (web)

Static, dependency-free read-only dashboard for the `MyNFT` ERC-721 contract that lives in
`../src/MyNFT.sol`.

* `index.html` — page markup plus the full contract reference (views, owner functions, errors, events)
* `styles.css` — styling
* `abi.js` — function selectors + return-data decoders + JSON-RPC reader (browser and Node)
* `app.js` — UI wiring
* `vercel.json` — static hosting config

No framework, no bundler, no npm dependencies: the page talks to an EVM node with plain
`eth_call` requests, so it renders the same on Vercel, on AppJet hosting or from `file://`
(a local file needs CORS on the RPC, so serve it over HTTP instead).

## Vercel

**Dashboard (one click):** *Add New… → Project → Import Git Repository* → pick this repo →
**Root Directory: `web`** → **Framework Preset: Other** → Build Command: *(empty)* →
Output Directory: *(leave default)* → **Deploy**. `web/vercel.json` supplies the headers.

**CLI:**

```bash
npm i -g vercel
vercel login
cd web && vercel --prod        # runs in your own Vercel account
```

Vercel hosts the page, not the contract: the NFT contract itself lives on-chain (Anvil,
Sepolia, mainnet). After deploying the contract with `make deploy-local` or
`make deploy-sepolia`, open the console and paste the address — or deep-link it:

```
https://<your-deployment>/?rpc=https://ethereum-sepolia-rpc.publicnode.com&address=0xYourContract
```

## Local preview

```bash
node ../server.js          # http://127.0.0.1:3000
```

## Check

```bash
node ../scripts/web-smoke.js   # deploys to a throwaway Anvil chain and asserts these readers
```
