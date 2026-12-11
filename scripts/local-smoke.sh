#!/usr/bin/env bash
# Local end-to-end smoke test against Anvil: deploy -> mint -> metadata -> withdraw.
# Run from the project root: bash scripts/local-smoke.sh
set -uo pipefail

export PATH="$PATH:$HOME/.foundry/bin"
PORT=${PORT:-8545}
RPC="http://127.0.0.1:$PORT"
ANVIL_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

cleanup() { [[ -n "${ANVIL_PID:-}" ]] && kill "$ANVIL_PID" 2>/dev/null; }
trap cleanup EXIT

anvil --port "$PORT" --silent >/tmp/anvil-smoke.log 2>&1 &
ANVIL_PID=$!
for _ in $(seq 1 40); do
  cast block-number --rpc-url "$RPC" >/dev/null 2>&1 && break
  sleep 0.25
done

echo "== deploy =="
MAX_SUPPLY=100 MINT_PRICE_WEI=10000000000000000 BASE_URI=ipfs://bafytest/ OPEN_SALE=true \
  make -s deploy-local 2>&1 | grep -E "contract   :|owner      :|price \(wei\)|max supply|sale open" || {
    echo "DEPLOY FAILED"; exit 1; }

NFT=$(jq -r '[.transactions[] | select(.contractAddress != null)][0].contractAddress' \
  broadcast/MyNFT.s.sol/31337/run-latest.json)
echo "NFT=$NFT"

echo "== metadata =="
echo "name      : $(cast call "$NFT" 'name()(string)' --rpc-url "$RPC")"
echo "symbol    : $(cast call "$NFT" 'symbol()(string)' --rpc-url "$RPC")"
echo "maxSupply : $(cast call "$NFT" 'maxSupply()(uint256)' --rpc-url "$RPC")"
echo "mintPrice : $(cast call "$NFT" 'mintPrice()(uint256)' --rpc-url "$RPC")"
echo "cost(2)   : $(cast call "$NFT" 'totalCost(uint256)(uint256)' 2 --rpc-url "$RPC")"
echo "saleActive: $(cast call "$NFT" 'saleActive()(bool)' --rpc-url "$RPC")"

echo "== mint 2 for 0.02 ETH =="
cast send "$NFT" 'mint(uint256)' 2 --value 0.02ether --private-key "$ANVIL_KEY" --rpc-url "$RPC" \
  | grep -E "^status" || { echo "MINT FAILED"; exit 1; }
echo "ownerOf(1) : $(cast call "$NFT" 'ownerOf(uint256)(address)' 1 --rpc-url "$RPC")"
echo "tokenURI(1): $(cast call "$NFT" 'tokenURI(uint256)(string)' 1 --rpc-url "$RPC")"
echo "totalMinted: $(cast call "$NFT" 'totalMinted()(uint256)' --rpc-url "$RPC")"
echo "balance    : $(cast balance "$NFT" --rpc-url "$RPC") wei"

echo "== withdraw =="
cast send "$NFT" 'withdraw()' --private-key "$ANVIL_KEY" --rpc-url "$RPC" | grep -E "^status"
echo "balance after: $(cast balance "$NFT" --rpc-url "$RPC") wei"

echo "== sale gate: mint must fail while closed =="
cast send "$NFT" 'setSaleActive(bool)' false --private-key "$ANVIL_KEY" --rpc-url "$RPC" >/dev/null
if cast send "$NFT" 'mint(uint256)' 1 --value 0.01ether --private-key "$ANVIL_KEY" --rpc-url "$RPC" >/tmp/mint-closed.log 2>&1; then
  echo "UNEXPECTED: mint succeeded while sale closed"; exit 1
else
  grep -o "SaleNotActive()" /tmp/mint-closed.log | head -1 || echo "reverted (custom error not decoded)"
fi

echo "== ownerMint still works while closed =="
cast send "$NFT" 'ownerMint(address,uint256)' 0x70997970C51812dc3A010C7d01b50e0d17dc79C8 1 \
  --private-key "$ANVIL_KEY" --rpc-url "$RPC" | grep -E "^status"
echo "ownerOf(3) : $(cast call "$NFT" 'ownerOf(uint256)(address)' 3 --rpc-url "$RPC")"
echo "SMOKE TEST OK"
