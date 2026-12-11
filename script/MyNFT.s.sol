// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {Script} from "forge-std/Script.sol";
import {console} from "forge-std/console.sol";

import {MyNFT} from "../src/MyNFT.sol";

/**
 * @title EnvConfig
 * @notice Small helper that reads environment variables and treats an *empty* value as "unset",
 *         so copying `.env.example` to `.env` and leaving a line blank still works.
 */
abstract contract EnvConfig is Script {
    /// @dev Foundry's placeholder sender, used when neither a key nor a wallet is supplied.
    address internal constant FOUNDRY_DEFAULT_SENDER = 0x1804c8AB1F12E6bbf3894d4083f33e07309d1f38;

    function _envString(string memory key, string memory fallbackValue) internal view returns (string memory) {
        string memory raw = vm.envOr(key, string(""));
        return bytes(raw).length == 0 ? fallbackValue : raw;
    }

    function _envUint(string memory key, uint256 fallbackValue) internal view returns (uint256) {
        string memory raw = vm.envOr(key, string(""));
        return bytes(raw).length == 0 ? fallbackValue : vm.parseUint(raw);
    }

    function _envAddress(string memory key, address fallbackValue) internal view returns (address) {
        string memory raw = vm.envOr(key, string(""));
        return bytes(raw).length == 0 ? fallbackValue : vm.parseAddress(raw);
    }

    function _envBool(string memory key, bool fallbackValue) internal view returns (bool) {
        string memory raw = vm.envOr(key, string(""));
        if (bytes(raw).length == 0) return fallbackValue;
        bytes32 h = keccak256(bytes(raw));
        return h == keccak256("true") || h == keccak256("1") || h == keccak256("yes");
    }

    /**
     * @dev Starts broadcasting.
     *      - If `PRIVATE_KEY` is set it is used (never hardcoded in this file).
     *      - Otherwise the CLI wallet is used: `--account <keystore>`, `--ledger`, `--trezor`
     *        or `--private-key`.
     */
    function _startBroadcast() internal returns (address deployer) {
        uint256 deployerKey = _envUint("PRIVATE_KEY", 0);
        if (deployerKey != 0) {
            deployer = vm.addr(deployerKey);
            vm.startBroadcast(deployerKey);
        } else {
            // With `--account/--ledger/--private-key` forge sets the script sender to that wallet.
            deployer = msg.sender;
            if (deployer == FOUNDRY_DEFAULT_SENDER) {
                revert DeployerKeyMissing();
            }
            vm.startBroadcast();
        }
    }

    /// @dev Raised instead of letting forge fail with its vague default-sender warning.
    error DeployerKeyMissing();
}

/**
 * @title MyNFTDeploy
 * @notice Deploys `MyNFT` to Anvil or Sepolia.
 *
 * Usage
 * -----
 *   Anvil:    forge script script/MyNFT.s.sol:MyNFTDeploy \
 *               --rpc-url http://127.0.0.1:8545 --broadcast
 *
 *   Sepolia:  forge script script/MyNFT.s.sol:MyNFTDeploy \
 *               --rpc-url $SEPOLIA_RPC_URL --broadcast --verify -vvvv
 *
 * Configuration comes from the environment (see `.env.example`):
 *   NFT_NAME, NFT_SYMBOL, MINT_PRICE_WEI, MAX_SUPPLY, BASE_URI, NFT_OWNER, OPEN_SALE
 */
contract MyNFTDeploy is EnvConfig {
    // Defaults used only when the matching environment variable is empty.
    string internal constant DEFAULT_NAME = "AppJet Genesis";
    string internal constant DEFAULT_SYMBOL = "AJG";
    uint256 internal constant DEFAULT_MINT_PRICE = 0.05 ether;
    uint256 internal constant DEFAULT_MAX_SUPPLY = 10_000;
    string internal constant DEFAULT_BASE_URI = "ipfs://bafybeigdyrzt5sfp7udm7hu76uh7y26nf3efuylqabf3oclgtqy55fbzdi/";

    function run() external returns (MyNFT nft) {
        // 1. Read configuration (never hardcode secrets or per-network values).
        string memory name = _envString("NFT_NAME", DEFAULT_NAME);
        string memory symbol = _envString("NFT_SYMBOL", DEFAULT_SYMBOL);
        uint256 mintPrice = _envUint("MINT_PRICE_WEI", DEFAULT_MINT_PRICE);
        uint256 maxSupply = _envUint("MAX_SUPPLY", DEFAULT_MAX_SUPPLY);
        string memory baseURI = _envString("BASE_URI", DEFAULT_BASE_URI);
        bool openSale = _envBool("OPEN_SALE", false);

        // 2. Start broadcasting from the deployer wallet.
        address deployer = _startBroadcast();
        address initialOwner = _envAddress("NFT_OWNER", deployer);

        // 3. Deploy (and optionally open the public sale in the same broadcast).
        nft = new MyNFT(name, symbol, mintPrice, maxSupply, baseURI, initialOwner);
        if (openSale) {
            nft.setSaleActive(true);
        }

        vm.stopBroadcast();

        // 4. Report what was deployed.
        console.log("");
        console.log("==================================================");
        console.log(" MyNFT deployed");
        console.log("==================================================");
        console.log(" contract   :", address(nft));
        console.log(" deployer   :", deployer);
        console.log(" owner      :", initialOwner);
        console.log(" name       :", name);
        console.log(" symbol     :", symbol);
        console.log(" price (wei):", mintPrice);
        console.log(" max supply :", maxSupply);
        console.log(" sale open  :", openSale);
        console.log(" base URI   :", baseURI);
        console.log("==================================================");
        console.log(" Verify (Sepolia):");
        console.log("   forge verify-contract <address> src/MyNFT.sol:MyNFT \\");
        console.log("     --chain sepolia --etherscan-api-key $ETHERSCAN_API_KEY");
        console.log("==================================================");
    }
}

/**
 * @title MintMyNFT
 * @notice Mints tokens from an already deployed collection.
 *
 * Usage
 * -----
 *   NFT_ADDRESS=0x... MINT_QUANTITY=2 \
 *   forge script script/MyNFT.s.sol:MintMyNFT \
 *     --rpc-url $SEPOLIA_RPC_URL --broadcast
 */
contract MintMyNFT is EnvConfig {
    function run() external returns (uint256 firstTokenId) {
        address nftAddress = _envAddress("NFT_ADDRESS", address(0));
        require(nftAddress != address(0), "MintMyNFT: NFT_ADDRESS env var is required");

        uint256 quantity = _envUint("MINT_QUANTITY", 1);
        MyNFT nft = MyNFT(nftAddress);
        uint256 cost = nft.totalCost(quantity);

        _startBroadcast();
        firstTokenId = nft.mint{value: cost}(quantity);
        vm.stopBroadcast();

        console.log("");
        console.log("Minted tokens from:", nftAddress);
        console.log("  quantity   :", quantity);
        console.log("  first id   :", firstTokenId);
        console.log("  total paid :", cost);
    }
}
