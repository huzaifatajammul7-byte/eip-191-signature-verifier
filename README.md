# MyNFT — ERC-721 NFT collection built with Foundry

A complete, production-minded ERC-721 NFT project: one Solidity contract, a full Foundry test
suite (unit + fuzz), and deployment scripts for Anvil and Sepolia. No frontend, no backend, no
JavaScript — only Solidity and Foundry files.

| | |
|---|---|
| Standard | ERC-721 (`@openzeppelin/contracts` v5.7.0) |
| Compiler | Solidity `0.8.28`, EVM `cancun` |
| Toolchain | Foundry (`forge` 1.10.1) |
| Tests | 72 passing (unit, revert, edge-case and fuzz) |
| Networks | Anvil (local) and Sepolia |

---

## 1. Project structure

The repository root **is** the `MyNFT/` project root:

```
MyNFT/
├── src/
│   └── MyNFT.sol              # the ERC-721 contract (mint, metadata, admin, withdraw)
├── test/
│   └── MyNFT.t.sol            # unit + fuzz + edge-case tests
├── script/
│   └── MyNFT.s.sol            # MyNFTDeploy (Anvil/Sepolia) + MintMyNFT helper
├── scripts/
│   ├── local-smoke.sh         # end-to-end Anvil check: deploy → mint → withdraw
│   └── web-smoke.js           # checks the console's readers against a real Anvil chain
├── web/                       # optional read-only dashboard (plain HTML/CSS/JS, no build)
│   ├── index.html             # page + full contract reference
│   ├── styles.css
│   ├── abi.js                 # selectors, return-data decoders, JSON-RPC reader
│   ├── app.js                 # UI wiring
│   ├── vercel.json            # static hosting headers for Vercel
│   └── README.md              # Vercel / local instructions for the site
├── server.js                  # dependency-free static server for the console
├── package.json               # `npm start` → node server.js (no dependencies)
├── Dockerfile                 # alpine image for container hosting (non-root, port 3000)
├── lib/
│   ├── forge-std/             # test/script standard library (v1.9.7)
│   └── openzeppelin-contracts/ # OpenZeppelin contracts (v5.7.0)
├── foundry.toml               # compiler, fuzz, RPC and Etherscan configuration
├── remappings.txt             # import aliases used by the compiler
├── Makefile                   # make build / test / deploy-local / deploy-sepolia
├── .env.example               # documented environment variables (copy to .env)
├── .gitignore                 # ignores out/, cache/, broadcast/ and .env
└── README.md
```

Dependencies are **vendored as plain source files** inside `lib/`, so `forge build` and
`forge test` work on a fresh clone with no `git submodule update`, no npm and no network access.
If you prefer submodules instead, run the `forge install` commands in section 3.3 and delete the
vendored folders.

---

## 2. Requirements (Windows WSL Ubuntu)

Everything below is run inside an Ubuntu shell on WSL. Install the distro once, from **Windows
PowerShell**:

```powershell
wsl --install -d Ubuntu
```

Then open **Ubuntu** from the Start menu and install the prerequisites:

```bash
sudo apt update && sudo apt install -y curl git make build-essential
```

### 2.1 Install Foundry

```bash
curl -L https://foundry.paradigm.xyz | bash
source ~/.bashrc          # or: exec bash
foundryup
```

`foundryup` installs `forge`, `cast`, `anvil` and `chisel` into `~/.foundry/bin`. Verify:

```bash
forge --version
anvil --version
cast --version
```

> **"forge: command not found"** — the installer appends `export PATH="$PATH:$HOME/.foundry/bin"`
> to `~/.bashrc`. If you are in a shell that was already open, run `source ~/.bashrc`. The included
> `Makefile` adds that directory to `PATH` itself, so `make test` also works in a stale shell.

---

## 3. Foundry setup, command by command

### 3.1 Initialize the project

```bash
forge init MyNFT
cd MyNFT
```

`forge init` creates `src/`, `test/`, `script/`, `lib/forge-std`, a sample `Counter.sol` contract,
a `foundry.toml` and a `.gitignore`. Delete the sample files, they are not used here:

```bash
rm -f src/Counter.sol test/Counter.t.sol script/Counter.s.sol
```

> This repository was laid out with `forge init` and then the sample files were replaced by
> `src/MyNFT.sol`, `test/MyNFT.t.sol` and `script/MyNFT.s.sol`.

### 3.2 Configure the Solidity compiler

The compiler is pinned in `foundry.toml` (no auto-detection, so a different local `solc` cannot
silently change behaviour):

```toml
solc_version = "0.8.28"
evm_version = "cancun"
optimizer = true
optimizer_runs = 200
auto_detect_solc = false
```

`forge` downloads and caches the right `solc` build automatically on the first compile, so no
manual `solc` install is required.

### 3.3 Install OpenZeppelin contracts

This repository already vendors them in `lib/openzeppelin-contracts` (v5.7.0). To install them
yourself with Foundry instead:

```bash
forge install OpenZeppelin/openzeppelin-contracts@v5.7.0
forge remappings > remappings.txt
```

The imports used by this project resolve through `remappings.txt`:

```
forge-std/=lib/forge-std/src/
@openzeppelin/contracts/=lib/openzeppelin-contracts/contracts/
```

so the contract can simply write:

```solidity
import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
```

### 3.4 Compile

```bash
forge build            # or: make build
forge build --sizes    # contract size against the 24 KB EIP-170 limit
```

### 3.5 Run the tests

```bash
forge test             # or: make test
forge test -vvv        # with traces for every test
forge test --gas-report
```

---

## 4. The contract: `src/MyNFT.sol`

```solidity
contract MyNFT is ERC721, IERC4906, Ownable, ReentrancyGuard
```

### 4.1 What it implements

| Requirement | Implementation |
|---|---|
| ERC-721 standard | OpenZeppelin `ERC721` (transfers, approvals, `balanceOf`, `ownerOf`, `safeTransferFrom`) |
| Name & symbol | Constructor arguments, exposed via `name()` / `symbol()` |
| Safe minting | `_safeMint` → contract recipients must implement `onERC721Received` |
| Token ID management | Sequential ids starting at **1**, tracked by `_nextTokenId`, never reused |
| Maximum supply | Immutable `maxSupply`, bounded by `HARD_CAP = 20_000` |
| Token URI metadata | `tokenURI(id)`: per-token URI, otherwise `baseURI + id` |
| Base URI support | Constructor value + owner-only `setBaseURI` |
| Owner-controlled minting | `ownerMint(to, quantity)` — free airdrops, works while the sale is closed |
| Mint price in ETH | Immutable `mintPrice` per token, plus `totalCost(quantity)` helper |
| Withdrawal | `withdraw()` to the owner and `withdrawTo(payable)` for a treasury |
| Access control | OpenZeppelin `Ownable` (`onlyOwner` on every admin/ETH function) |
| Custom errors | 11 typed errors instead of revert strings |
| Events | `NFTMinted`, `BaseURIUpdated`, `TokenURIUpdated`, `SaleStatusUpdated`, `Withdrawn` + ERC-4906 `MetadataUpdate`/`BatchMetadataUpdate` |
| Secure ETH handling | Checks-effects-interactions, surplus refunds, `call` + explicit failure check |
| Reentrancy protection | `nonReentrant` on `mint`, `ownerMint`, `withdraw`, `withdrawTo` |

### 4.2 Public API

```solidity
// buying
function mint(uint256 quantity) external payable returns (uint256 firstTokenId);
function ownerMint(address to, uint256 quantity) external onlyOwner returns (uint256 firstTokenId);

// admin
function setSaleActive(bool active) external onlyOwner;
function setBaseURI(string calldata newBaseURI) external onlyOwner;
function setTokenURI(uint256 tokenId, string calldata newTokenURI) external onlyOwner;

// ETH
function withdraw() external onlyOwner;
function withdrawTo(address payable to) external onlyOwner;

// views
function totalMinted() external view returns (uint256);
function nextTokenId() external view returns (uint256);
function remainingSupply() external view returns (uint256);
function baseURI() external view returns (string memory);
function price() external view returns (uint256);
function totalCost(uint256 quantity) external view returns (uint256);
function maxSupply() external view returns (uint256);   // public immutable
function mintPrice() external view returns (uint256);   // public immutable
function HARD_CAP() external view returns (uint256);    // constant
```

### 4.3 Custom errors

```solidity
MaxSupplyExceeded(maxSupply, minted, requested)   InvalidMaxSupply(maxSupply)
MaxSupplyAboveHardCap(maxSupply, hardCap)         InsufficientPayment(required, sent)
RefundFailed(to, amount)                          SaleNotActive()
InvalidQuantity()                                 InvalidRecipient()
EmptyBaseURI()                                    NoFundsToWithdraw()
WithdrawFailed(to, amount)
```

Plus OpenZeppelin's own typed errors: `OwnableUnauthorizedAccount`, `OwnableInvalidOwner`,
`ERC721InvalidReceiver`, `ERC721NonexistentToken`, `ERC721InsufficientApproval`,
`ReentrancyGuardReentrantCall`.

### 4.4 Design decisions worth knowing

- **Immutable price and supply.** Neither can be changed after deployment, so collectors can
  never be surprised by a price increase and the cap cannot be raised later.
- **Sale gate.** `mint` requires `saleActive`; the owner opens it with `setSaleActive(true)`.
  `ownerMint` ignores the gate (airdrops are always possible) but still respects `maxSupply`.
- **Surplus refunds.** `mint` refunds `msg.value - cost`; if the refund cannot be delivered the
  whole transaction reverts with `RefundFailed` (no ETH is trapped).
- **Supply check before payment check.** `MaxSupplyExceeded` is raised before
  `InsufficientPayment`, so a sold-out collection reports the real reason.
- **Metadata override semantics.** `setTokenURI(id, uri)` makes `uri` the *complete* token URI.
  Without a per-token URI, `tokenURI` returns `baseURI + id` (e.g. `ipfs://CID/7`). ERC-4906
  events (`MetadataUpdate`, `BatchMetadataUpdate`) tell marketplaces to refresh their cache.
- **No burn.** Tokens cannot be burned, which keeps ids and metadata deterministic.

### 4.5 ETH safety

```solidity
// checks → effects (mint) → interactions (refund/withdraw)
uint256 cost = mintPrice * quantity;
if (msg.value < cost) revert InsufficientPayment(cost, msg.value);

firstTokenId = _mintBatch(msg.sender, quantity, mintPrice);   // effects + NFT transfer

uint256 refund = msg.value - cost;
if (refund > 0) {
    (bool ok,) = payable(msg.sender).call{value: refund}("");
    if (!ok) revert RefundFailed(msg.sender, refund);
}
```

Every function that mints or sends ETH is `nonReentrant`, and `withdraw`/`withdrawTo` re-read
`address(this).balance` once, transfer it, and only then emit. `forge test` includes a
re-entrancy attack contract that calls `mint` from inside `onERC721Received` and asserts it is
rejected with `ReentrancyGuardReentrantCall`.

---

## 5. ERC-721 concepts used here

**The standard.** ERC-721 is the Ethereum standard for non-fungible tokens: every token has a
unique `uint256` id and exactly one owner. The interface defines `balanceOf`, `ownerOf`,
`transferFrom`, `safeTransferFrom`, `approve`, `setApprovalForAll`, `getApproved`,
`isApprovedForAll`, plus the `Transfer`/`Approval`/`ApprovalForAll` events. `ERC721Metadata`
adds `name`, `symbol` and `tokenURI`; `ERC165` (`supportsInterface`) lets other contracts detect
which of these interfaces a contract implements.

**Ownership.** The NFT contract stores `mapping(uint256 => address) _owners`. Ownership moves
only through `transferFrom` / `safeTransferFrom`, which the token owner or an approved operator
may call. Approvals are per token (`approve`) or blanket (`setApprovalForAll`). `ownerOf` reverts
for a token that does not exist — in this contract that is `ERC721NonexistentToken`.

**Token IDs.** Ids are assigned sequentially starting at 1 (`_nextTokenId`), so
`totalMinted() == _nextTokenId - 1` and `remainingSupply()` is exact. Ids are never reused, so an
id always maps to the same token and off-chain indexers stay consistent. `maxSupply` caps the
final id at `maxSupply`.

**Metadata and `tokenURI`.** Wallets and marketplaces call `tokenURI(id)` to find the token's
JSON metadata (`name`, `description`, `image`, attributes). This contract returns the per-token
URI when the owner set one, otherwise `baseURI + id`. Typical setups:

- IPFS directory: `baseURI = "ipfs://<CID>/"` → `ipfs://<CID>/1`, `ipfs://<CID>/2`, …
- Per-token files: `setTokenURI(1, "ipfs://<CID>/rare-1.json")`
- HTTPS gateway: `https://gateway.pinata.cloud/ipfs/<CID>/`

**Safe minting / safe transfer.** `_safeMint` and `safeTransferFrom` check that a *contract*
recipient can handle NFTs by calling `onERC721Received`, and revert with
`ERC721InvalidReceiver` if the hook is missing or returns the wrong value. That prevents NFTs
from being permanently stuck in contracts that cannot transfer them out. This is why every mint
in this contract goes through `_safeMint`.

**OpenZeppelin implementation.** Rather than re-implementing the standard, this contract builds
on audited OpenZeppelin v5 components:

| Component | Why |
|---|---|
| `ERC721` | The standard itself: balances, approvals, transfers, `_safeMint`, ERC-165 |
| `Ownable` | Single-owner access control with `OwnableUnauthorizedAccount` errors |
| `ReentrancyGuard` | `nonReentrant` modifier against re-entrant ETH callbacks |
| `Strings` | `uint256 → string` for `tokenURI` |
| `IERC4906` | `MetadataUpdate` / `BatchMetadataUpdate` events for metadata refreshes |

---

## 6. Testing — `test/MyNFT.t.sol`

```bash
forge test                  # 72 tests
forge test -vvv             # traces (logs, calls, gas)
forge test --match-test Mint
forge test --match-test testFuzz --fuzz-runs 5000
forge test --gas-report
FOUNDRY_PROFILE=ci forge test   # 2000 fuzz runs + deeper invariants
```

Coverage by area:

| Area | Example tests |
|---|---|
| Deployment | `test_InitialState`, `test_MetadataIsSet`, `test_SupportsExpectedInterfaces`, `test_RevertWhen_MaxSupplyIsZero`, `test_RevertWhen_MaxSupplyAboveHardCap`, `test_RevertWhen_OwnerIsZeroAddress`, `test_RevertWhen_BaseURIIsEmpty` |
| Minting | `test_MintTransfersOwnershipAndUpdatesState`, `test_MintMultipleInOneTransaction`, `test_MintEmitsNFTMintedEvent`, `test_OwnerMintWorksWhileSaleIsClosed`, `test_OwnerMintEmitsZeroPriceEvent` |
| Ownership | `test_OwnerOfAndBalanceOf`, `test_MintFromTwoAccountsKeepsOwnershipSeparate`, `test_TransferredTokenKeepsMetadataAndId`, `test_OwnerCanBeTransferredAndKeepsPrivileges` |
| Token URI | `test_TokenURIUsesBaseURIAndTokenId`, `test_TokenURIFollowsBaseURIUpdate`, `test_SetTokenURIOverridesBaseURI`, `test_SetBaseURIEmitsEvent`, `test_SoldOutCollectionStillServesMetadata` |
| Max supply | `test_MintExactMaxSupplySucceeds`, `test_RevertWhen_MaxSupplyExceededByOne`, `test_RevertWhen_QuantityExceedsMaxSupplyInSingleTransaction`, `test_OwnerMintRespectsMaxSupply` |
| Mint price | `test_TotalCostIsPriceTimesQuantity`, `test_RevertWhen_Underpaid`, `test_RevertWhen_NoPaymentSent`, `test_RefundsExcessPayment`, `test_FreeMintRefundsEverything`, `test_SupplyCheckRunsBeforePaymentCheck` |
| Withdrawal | `test_WithdrawSendsFullBalanceToOwner`, `test_WithdrawToCustomAddress`, `test_WithdrawEmitsEvent`, `test_WithdrawCanBeRepeatedForNewSales`, `test_RevertWhen_WithdrawWithNoFunds`, `test_RevertWhen_WithdrawToZeroAddress` |
| Access control | `test_RevertWhen_WithdrawByNonOwner`, `test_RevertWhen_WithdrawToByNonOwner`, `test_RevertWhen_NonOwnerSetsBaseURI`, `test_RevertWhen_NonOwnerSetsTokenURI`, `test_RevertWhen_NonOwnerSetsSaleActive`, `test_RevertWhen_OwnerMintCallerIsNotOwner` |
| Transfers | `test_TransferFromUpdatesOwnership`, `test_ApprovedOperatorCanTransfer`, `test_ApprovalForAllAllowsTransfer`, `test_SafeTransferToReceiverContract`, `test_RevertWhen_UnauthorizedTransfer`, `test_RevertWhen_TransferToZeroAddress` |
| Invalid mints | `test_RevertWhen_SaleIsNotActive`, `test_RevertWhen_QuantityIsZero`, `test_RevertWhen_OwnerMintQuantityIsZero`, `test_RevertWhen_OwnerMintToZeroAddress`, `test_RevertWhen_MintingToContractWithoutHook`, `test_RevertWhen_RefundCannotBeDelivered` |
| Edge cases | `test_SafeMintToContractWithReceiverHook`, `test_ReentrancyIsBlockedDuringMint`, `test_RevertWhen_SafeTransferToNonReceiverContract`, `test_RevertWhen_SetTokenURIForNonexistentToken`, `test_RevertWhen_TokenURIOfNonexistentToken`, `test_RevertWhen_WithdrawToContractThatRejectsEth` |
| Fuzz | `testFuzz_MintCostAccounting`, `testFuzz_SequentialTokenIds`, `testFuzz_MintQuantityWithinSupply`, `testFuzz_SupplyCapNeverExceeded`, `testFuzz_OwnerMintIsFree`, `testFuzz_WithdrawEmptiesContract`, `testFuzz_TransferOwnershipOfToken` |

The fuzz tests are bounded (`bound`, `vm.assume`) so the inputs stay meaningful: prices between
1 wei and 2 ether, quantities within `maxSupply`, and random receivers that are never the NFT
contract itself. `foundry.toml` pins `seed = "0x1234"` for reproducible runs and `max_test_rejects`
so a rejected assumption cannot stall a campaign.

Helper contracts in the test file model real recipients:

- `GoodReceiver` — `ERC721Holder`, accepts NFTs.
- `BadReceiver` — no hook, reverting fallback → `ERC721InvalidReceiver`.
- `NoReceiveMinter` — valid NFT receiver that rejects ETH → `RefundFailed`.
- `ReentrantMinter` — re-enters `mint` from `onERC721Received` → `ReentrancyGuardReentrantCall`.

---

## 7. Deployment

### 7.1 Environment variables

```bash
cp .env.example .env
```

`.env` is git-ignored. **Never hardcode or commit a private key.** The deploy script reads
`PRIVATE_KEY` from the environment; if it is empty, `forge` uses its own CLI wallet
(`--account`, `--ledger`, `--trezor` or `--private-key`).

| Variable | Purpose | Default |
|---|---|---|
| `PRIVATE_KEY` | Deployer key (Sepolia only; Anvil's key is public) | — (use CLI wallet) |
| `SEPOLIA_RPC_URL` | Sepolia JSON-RPC endpoint (Alchemy/Infura/Ankr) | — |
| `ETHERSCAN_API_KEY` | Contract verification | — |
| `NFT_NAME` / `NFT_SYMBOL` | Collection name and symbol | `AppJet Genesis` / `AJG` |
| `MINT_PRICE_WEI` | Price per token in wei | `50000000000000000` (0.05 ETH) |
| `MAX_SUPPLY` | Collection cap (≤ 20000) | `10000` |
| `BASE_URI` | Metadata prefix | example IPFS URI |
| `NFT_OWNER` | Owner after deployment (defaults to the deployer) | deployer |
| `OPEN_SALE` | Open the public sale in the same broadcast | `false` |

### 7.2 Local deployment with Anvil

Terminal 1 — start the local chain:

```bash
anvil
```

Anvil prints 10 funded accounts and their private keys (well-known test keys, never use them on
a real network) and listens on `http://127.0.0.1:8545`.

Terminal 2 — deploy:

```bash
make deploy-local
# equivalent to:
forge script script/MyNFT.s.sol:MyNFTDeploy \
  --rpc-url http://127.0.0.1:8545 \
  --broadcast
```

The script prints the contract address and the configuration it used. Without `--broadcast`
it is a dry run (simulation only). Broadcast artifacts land in `broadcast/` (git-ignored).

`make deploy-local` signs with **Anvil account #0**, the public test key that Anvil prints on
startup (worthless outside your local chain). Override it for a custom chain with
`make deploy-local ANVIL_KEY=0x<your-local-key>`. Running the raw `forge script` command needs a
deployer too: either `PRIVATE_KEY=0x...` in `.env` or a CLI wallet (`--private-key`, `--account`).

To check the whole flow in one command — deploy, read metadata, mint, withdraw, and the sale gate:

```bash
bash scripts/local-smoke.sh
```

Interact with `cast`:

```bash
export NFT=0x<deployed-address>
export ANVIL_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80  # anvil #0

cast call $NFT "name()(string)"
cast call $NFT "maxSupply()(uint256)"
cast call $NFT "tokenURI(uint256)(string)" 1

# owner opens the sale
cast send $NFT "setSaleActive(bool)" true --private-key $ANVIL_KEY --rpc-url http://127.0.0.1:8545

# mint 1 token for 0.05 ETH
cast send $NFT "mint(uint256)" 1 --value 0.05ether \
  --private-key $ANVIL_KEY --rpc-url http://127.0.0.1:8545

cast call $NFT "ownerOf(uint256)(address)" 1
cast call $NFT "totalMinted()(uint256)"

# withdraw the proceeds
cast send $NFT "withdraw()" --private-key $ANVIL_KEY --rpc-url http://127.0.0.1:8545
```

Or mint through the script:

```bash
NFT_ADDRESS=$NFT MINT_QUANTITY=2 make -s deploy-local   # same RPC, uses MintMyNFT below
forge script script/MyNFT.s.sol:MintMyNFT \
  --rpc-url http://127.0.0.1:8545 --broadcast
```

### 7.3 Sepolia deployment

1. Fund the deployer address with Sepolia ETH from a faucet
   (`https://sepoliafaucet.com`, `https://faucet.quicknode.com/ethereum/sepolia`).
2. Create an RPC URL (Alchemy/Infura/Ankr) and an Etherscan API key.
3. Fill `.env`:

```bash
PRIVATE_KEY=0x...            # throwaway deployer key, never a mainnet key
SEPOLIA_RPC_URL=https://eth-sepolia.g.alchemy.com/v2/<key>
ETHERSCAN_API_KEY=...
NFT_NAME="My Genesis Collection"
NFT_SYMBOL=MGC
MINT_PRICE_WEI=50000000000000000
MAX_SUPPLY=1000
BASE_URI=ipfs://<CID>/
OPEN_SALE=true
```

4. Simulate, then broadcast and verify:

```bash
# dry run: prints traces, sends nothing
forge script script/MyNFT.s.sol:MyNFTDeploy --rpc-url $SEPOLIA_RPC_URL -vvvv

# broadcast + verify
make deploy-sepolia
# equivalent to:
forge script script/MyNFT.s.sol:MyNFTDeploy \
  --rpc-url $SEPOLIA_RPC_URL --broadcast --verify -vvvv
```

`foundry.toml` already defines the `sepolia` RPC alias and the Etherscan endpoint, so
`--rpc-url sepolia` and `--verify` work without extra flags.

### 7.4 Verification (optional)

```bash
forge verify-contract <address> src/MyNFT.sol:MyNFT \
  --chain sepolia \
  --etherscan-api-key $ETHERSCAN_API_KEY \
  --constructor-args $(cast abi-encode "c(string,string,uint256,uint256,string,address)" \
      "My Genesis Collection" "MGC" 50000000000000000 1000 "ipfs://<CID>/" <owner>)
```

`--verify` during `forge script` does the same automatically; constructor arguments are read from
the broadcast artifact. If verification fails only because of rate limits, retry with
`forge verify-contract ... --watch`.

### 7.5 Makefile targets

```bash
make build          # forge build
make test           # forge test
make test-v         # forge test -vvv
make test-fuzz      # fuzz tests only
make gas            # gas report
make deploy-local   # deploy to Anvil
make deploy-sepolia # deploy + verify on Sepolia
make clean          # forge clean
```

---

## 8. Security notes

- Private keys live only in `.env` (git-ignored) or in a hardware/keystore wallet. Nothing is
  hardcoded in the scripts.
- Price and supply are immutable, so they cannot be changed after collectors buy.
- Every ETH-moving or minting function is `nonReentrant` and follows
  checks-effects-interactions; failed refunds/withdrawals revert instead of trapping funds.
- `withdraw`/`withdrawTo` are owner-only and reject the zero address.
- Mints use `_safeMint`, so NFTs cannot be locked in contracts without a receiver hook.
- `forge lint` reports three intentional findings: a `MetadataUpdate`-style event emitted after
  an external call in the batch mint loop, and `arbitrary-send-eth` in `withdrawTo`. Both are
  expected: the recipient of `withdrawTo` is chosen by the owner, and the batch loop must emit
  one `NFTMinted` per token. They stay visible as warnings rather than being suppressed.

---

## 9. Troubleshooting (WSL)

| Symptom | Fix |
|---|---|
| `forge: command not found` | `source ~/.bashrc`, or `export PATH="$PATH:$HOME/.foundry/bin"` |
| `Error: failed to resolve file: @openzeppelin/...` | `forge remappings > remappings.txt`, or reinstall deps (section 3.3) |
| `error: linker 'cc' not found` during `forge build` | `sudo apt install build-essential` |
| `anvil: command not found` | `foundryup` again; check `~/.foundry/bin` |
| `insufficient funds for gas` on Sepolia | fund the deployer address from a Sepolia faucet |
| Slow first compile | `forge` is downloading the pinned `solc` 0.8.28 build (one time) |
| Windows line endings break scripts | `git config --global core.autocrlf input` and re-clone |

---

## 10. Verified state of this repository

```
forge build   → Compiler run successful (solc 0.8.28)
forge test    → 72 passed; 0 failed; 0 skipped
```

End-to-end check against a real Anvil node (`bash scripts/local-smoke.sh`) confirmed:
deployment, `name`/`symbol`/`maxSupply`/`mintPrice`/`totalCost` reads, `mint` of 2 tokens for
0.02 ETH, `tokenURI(1) == "ipfs://bafytest/1"`, `withdraw` leaving a zero balance, `mint`
reverting while the sale is closed, and `ownerMint` still working while closed.

The console's readers are verified separately by `node scripts/web-smoke.js`, which deploys to a
throwaway Anvil chain and asserts real on-chain values (`name`, `symbol`, `owner`, `maxSupply`,
`HARD_CAP`, `mintPrice`, `saleActive`, `totalMinted`, `nextTokenId`, `remainingSupply`,
`baseURI`, `totalCost`, balance, `ownerOf`, `tokenURI`) plus clean revert reporting for a
nonexistent token and for a non-contract address.

---

## 11. Web console — `web/`

The contract is the deliverable; `web/` is an optional read-only dashboard for it. It is plain
HTML/CSS/JS with **no framework, no bundler and no npm dependencies**, so there is nothing to
build and nothing to keep patched. It talks to an EVM node with raw JSON-RPC `eth_call`
requests (selectors and decoders are in `web/abi.js`), which means:

- no wallet, no key and no transaction — it can only read;
- it works against Anvil, Sepolia, mainnet or any other EVM RPC you paste in;
- the same files run from a static host, a container or `node server.js`.

What the page shows: collection name/symbol, owner, minted vs max supply, remaining supply,
mint price (ETH + wei), sale status, next token id, `totalCost(3)`, contract balance, base URI,
a token inspector (`ownerOf` + `tokenURI`) and a mint-cost calculator.

Preview locally:

```bash
node server.js            # http://127.0.0.1:3000
```

Point it at a deployment either in the form or with a deep link:

```
http://127.0.0.1:3000/?rpc=http://127.0.0.1:8545&address=0xYourContract
```

---

## 12. Deploying the console

### 12.1 Vercel

Vercel hosts the **website**, not the contract (the NFT lives on-chain). The repo is already
configured for it — `web/vercel.json` supplies the security headers and there is no build step.

Dashboard: **Add New… → Project → Import Git Repository** → pick this repo →
**Root Directory `web`** → **Framework Preset `Other`** → Build Command *(empty)* →
Output Directory *(default)* → **Deploy**.

CLI (in your own Vercel account):

```bash
npm i -g vercel
vercel login
cd web && vercel --prod
```

### 12.2 AppJet hosting

The same site runs in the container image defined by `Dockerfile` (alpine, non-root, port 3000,
`node server.js`):

```bash
curl -s https://<your-app-host>/healthz    # {"status":"ok"}
```
