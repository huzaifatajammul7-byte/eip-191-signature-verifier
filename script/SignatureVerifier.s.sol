// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import "forge-std/Script.sol";
import "../src/SignatureVerifier.sol";

/// @title SignatureVerifierDeploy
/// @dev Foundry deployment script for SignatureVerifier contract
///
/// Usage:
///   # Local development with Anvil:
///   anvil &
///   forge script script/SignatureVerifier.s.sol --rpc-url http://127.0.0.1:8545 --broadcast -vvvv
///
///   # Sepolia testnet deployment:
///   forge script script/SignatureVerifier.s.sol --rpc-url $SEPOLIA_RPC_URL --broadcast --verify --etherscan-api-key $ETHERSCAN_API_KEY -vvvv
///
/// Environment Variables:
///   SEPOLIA_RPC_URL  - RPC URL for Sepolia testnet
///   ETHERSCAN_API_KEY - Etherscan API key for contract verification
///   PRIVATE_KEY      - Private key for deployment account (optional, uses default if not set)
contract SignatureVerifierDeploy is Script {
    function run() external {
        // Determine which network to deploy to
        string memory rpcUrl = vm.envString("SEPOLIA_RPC_URL");

        // If SEPOLIA_RPC_URL is not set, assume local Anvil/RPC URL from env or default
        if (bytes(rpcUrl).length == 0) {
            rpcUrl = vm.envOr("RPC_URL", "http://127.0.0.1:8545");
        }

        // Get the deployer private key from environment or use default Anvil key
        address deployer = vm.envAddress("DEPLOYER_ADDRESS");
        uint256 privateKey;

        if (deployer != address(0)) {
            // Derive private key from known address (for demonstration)
            // In production, use vm.getKey() or proper key management
            privateKey = vm.envUint("PRIVATE_KEY");
        } else {
            // Default Anvil private key (account #0)
            privateKey = 0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
            deployer = vm.addr(privateKey);
        }

        // Start broadcasting
        vm.startBroadcast(privateKey);

        // Deploy the SignatureVerifier contract
        SignatureVerifier verifier = new SignatureVerifier();

        // Log deployment details
        console.log("===========================================");
        console.log("SignatureVerifier Deployed");
        console.log("===========================================");
        console.log("Deployer:", deployer);
        console.log("Contract Address:", address(verifier));
        console.log("Chain ID:", block.chainid);
        console.log("===========================================");
        console.log("");
        console.log("Contract Functions:");
        console.log("  - getSignerSimple(uint256,uint8,bytes32,bytes32) -> address");
        console.log("  - verifySignerSimple(uint256,uint8,bytes32,bytes32,address) -> bool");
        console.log("  - getSigner191(uint256,uint8,bytes32,bytes32) -> address");
        console.log("  - verifySigner191(uint256,uint8,bytes32,bytes32,address) -> bool");
        console.log("  - getSignerPersonalMessage(bytes32,uint8,bytes32,bytes32) -> address");
        console.log("  - verifyPersonalMessage(bytes32,uint8,bytes32,bytes32,address) -> bool");
        console.log("  - getEthSignedMessageHash(bytes32) -> bytes32");
        console.log("  - getSignerEIP712(uint256,uint8,bytes32,bytes32) -> address");
        console.log("  - verifySigner712(uint256,uint8,bytes32,bytes32,address) -> bool");
        console.log("  - getSignerReplayResistant(uint256,uint256,uint256,uint8,bytes32,bytes32) -> address");
        console.log("  - verifySignerReplayResistant(ReplayResistantMessage,uint8,bytes32,bytes32,address) -> bool");
        console.log("  - getDomainSeparator() -> bytes32");
        console.log("  - getEIP712Domain() -> (string,string,uint256,address)");
        console.log("===========================================");
        console.log("");
        console.log("Immutable/Constant Values:");
        console.log("  i_domain_separator:", verifier.i_domain_separator());
        console.log("  MESSAGE_TYPEHASH:", verifier.MESSAGE_TYPEHASH());
        console.log("  REPLAY_RESISTANT_MESSAGE_TYPEHASH:", verifier.REPLAY_RESISTANT_MESSAGE_TYPEHASH());
        console.log("===========================================");

        vm.stopBroadcast();
    }
}
