# ---------------------------------------------------------------------------
# MyNFT — convenience targets for Foundry (Windows WSL / Linux / macOS)
#
# Foundry installs its binaries into ~/.foundry/bin, so add that directory to
# PATH here as well: a shell that has not been reloaded yet would otherwise
# report "forge: command not found".
# ---------------------------------------------------------------------------
export PATH := $(HOME)/.foundry/bin:$(PATH)

# Load .env if present (never commit it). Variables are exported to forge.
ifneq (,$(wildcard .env))
include .env
export
endif

FORGE ?= forge
RPC_URL ?= http://127.0.0.1:8545

# Anvil account #0 — a PUBLIC test key that anvil prints on startup. It only holds funds on
# your local chain and is worthless on any real network. Override it for a custom chain:
#   make deploy-local ANVIL_KEY=0x<your-local-key>
ANVIL_KEY ?= 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80

.PHONY: help build test test-v test-fuzz gas clean deploy-local deploy-sepolia verify

help:
	@echo "make build          - compile contracts (forge build)"
	@echo "make test           - run the full test suite (forge test)"
	@echo "make test-v         - run tests with traces (forge test -vvv)"
	@echo "make test-fuzz      - run fuzz tests only"
	@echo "make gas            - gas report for the test suite"
	@echo "make deploy-local   - deploy to a local Anvil node (RPC_URL=$(RPC_URL))"
	@echo "make deploy-sepolia - deploy to Sepolia using SEPOLIA_RPC_URL"
	@echo "make clean          - remove build artifacts"

build:
	$(FORGE) build

test:
	$(FORGE) test

test-v:
	$(FORGE) test -vvv

test-fuzz:
	$(FORGE) test --match-test testFuzz -vv

gas:
	$(FORGE) test --gas-report

deploy-local:
	PRIVATE_KEY=$(ANVIL_KEY) $(FORGE) script script/MyNFT.s.sol:MyNFTDeploy --rpc-url $(RPC_URL) --broadcast -vv

deploy-sepolia:
	$(FORGE) script script/MyNFT.s.sol:MyNFTDeploy --rpc-url $(SEPOLIA_RPC_URL) --broadcast --verify -vvvv

clean:
	$(FORGE) clean
