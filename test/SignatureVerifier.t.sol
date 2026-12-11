// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import "forge-std/Test.sol";
import "../src/SignatureVerifier.sol";

contract SignatureVerifierTest is Test {
    SignatureVerifier public verifier;
    uint256 public constant PRIVATE_KEY = 0xA11CE;
    address public signer;

    function setUp() public {
        verifier = new SignatureVerifier();
        signer = vm.addr(PRIVATE_KEY);
    }

    /*//////////////////////////////////////////////////////////////
                           SIMPLE SIGNATURES
    //////////////////////////////////////////////////////////////*/

    function testSimpleSignature() public {
        uint256 message = 42;
        bytes32 messageHash = bytes32(message);

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, messageHash);

        address recovered = verifier.getSignerSimple(message, v, r, s);
        assertEq(recovered, signer, "Simple signature signer mismatch");

        bool verified = verifier.verifySignerSimple(message, v, r, s, signer);
        assertTrue(verified, "Simple signature verification failed");
    }

    function testSimpleSignatureWrongSigner() public {
        uint256 message = 42;
        bytes32 messageHash = bytes32(message);

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, messageHash);

        address wrongSigner = address(0x1234);
        vm.expectRevert();
        verifier.verifySignerSimple(message, v, r, s, wrongSigner);
    }

    /*//////////////////////////////////////////////////////////////
                           EIP-191 SIGNATURES
    //////////////////////////////////////////////////////////////*/

    function testEIP191Signature() public {
        uint256 message = 100;
        bytes1 prefix = bytes1(0x19);
        bytes1 eip191Version = bytes1(0);
        address validator = address(verifier);
        bytes32 applicationData = bytes32(message);

        bytes32 hash = keccak256(abi.encodePacked(prefix, eip191Version, validator, applicationData));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, hash);

        address recovered = verifier.getSigner191(message, v, r, s);
        assertEq(recovered, signer, "EIP-191 signer mismatch");

        bool verified = verifier.verifySigner191(message, v, r, s, signer);
        assertTrue(verified, "EIP-191 verification failed");
    }

    function testEIP191SignatureWrongSigner() public {
        uint256 message = 100;
        bytes1 prefix = bytes1(0x19);
        bytes1 eip191Version = bytes1(0);
        address validator = address(verifier);
        bytes32 applicationData = bytes32(message);

        bytes32 hash = keccak256(abi.encodePacked(prefix, eip191Version, validator, applicationData));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, hash);

        address wrongSigner = address(0x5678);
        vm.expectRevert();
        verifier.verifySigner191(message, v, r, s, wrongSigner);
    }

    /*//////////////////////////////////////////////////////////////
                           EIP-712 SIGNATURES
    //////////////////////////////////////////////////////////////*/

    function testEIP712Signature() public {
        uint256 message = 200;

        // Build the EIP-712 digest
        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01);
        bytes32 domainSeparator = verifier.i_domain_separator();
        bytes32 structHash = keccak256(abi.encode(verifier.MESSAGE_TYPEHASH(), message));
        bytes32 digest = keccak256(abi.encodePacked(prefix, eip712Version, domainSeparator, structHash));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, digest);

        address recovered = verifier.getSignerEIP712(message, v, r, s);
        assertEq(recovered, signer, "EIP-712 signer mismatch");

        bool verified = verifier.verifySigner712(message, v, r, s, signer);
        assertTrue(verified, "EIP-712 verification failed");
    }

    function testEIP712SignatureWrongSigner() public {
        uint256 message = 200;

        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01);
        bytes32 domainSeparator = verifier.i_domain_separator();
        bytes32 structHash = keccak256(abi.encode(verifier.MESSAGE_TYPEHASH(), message));
        bytes32 digest = keccak256(abi.encodePacked(prefix, eip712Version, domainSeparator, structHash));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, digest);

        address wrongSigner = address(0xABCD);
        vm.expectRevert();
        verifier.verifySigner712(message, v, r, s, wrongSigner);
    }

    /*//////////////////////////////////////////////////////////////
                  REPLAY RESISTANT SIGNATURES
    //////////////////////////////////////////////////////////////*/

    function testReplayResistantSignature() public {
        uint256 message = 300;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = 1;

        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01);
        bytes32 domainSeparator = verifier.i_domain_separator();
        bytes32 structHash = keccak256(
            abi.encode(verifier.REPLAY_RESISTANT_MESSAGE_TYPEHASH(), message, deadline, nonce)
        );
        bytes32 digest = keccak256(abi.encodePacked(prefix, eip712Version, domainSeparator, structHash));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, digest);

        SignatureVerifier.ReplayResistantMessage memory msg = SignatureVerifier.ReplayResistantMessage({
            number: message,
            deadline: deadline,
            nonce: nonce
        });

        bool verified = verifier.verifySignerReplayResistant(msg, v, r, s, signer);
        assertTrue(verified, "Replay-resistant verification failed");

        // Verify nonce was marked as used
        assertTrue(verifier.noncesUsed(signer, nonce), "Nonce should be marked as used");
        assertEq(verifier.latestNonce(signer), nonce, "Latest nonce should be updated");
    }

    function testReplayResistantSignatureExpired() public {
        uint256 message = 300;
        uint256 deadline = block.timestamp - 1; // Already expired
        uint256 nonce = 1;

        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01);
        bytes32 domainSeparator = verifier.i_domain_separator();
        bytes32 structHash = keccak256(
            abi.encode(verifier.REPLAY_RESISTANT_MESSAGE_TYPEHASH(), message, deadline, nonce)
        );
        bytes32 digest = keccak256(abi.encodePacked(prefix, eip712Version, domainSeparator, structHash));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, digest);

        SignatureVerifier.ReplayResistantMessage memory msg = SignatureVerifier.ReplayResistantMessage({
            number: message,
            deadline: deadline,
            nonce: nonce
        });

        vm.expectRevert("Expired");
        verifier.verifySignerReplayResistant(msg, v, r, s, signer);
    }

    function testReplayResistantSignatureNonceReplay() public {
        uint256 message = 300;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = 1;

        // First signature succeeds
        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01);
        bytes32 domainSeparator = verifier.i_domain_separator();
        bytes32 structHash = keccak256(
            abi.encode(verifier.REPLAY_RESISTANT_MESSAGE_TYPEHASH(), message, deadline, nonce)
        );
        bytes32 digest = keccak256(abi.encodePacked(prefix, eip712Version, domainSeparator, structHash));

        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, digest);

        SignatureVerifier.ReplayResistantMessage memory msg = SignatureVerifier.ReplayResistantMessage({
            number: message,
            deadline: deadline,
            nonce: nonce
        });

        assertTrue(verifier.verifySignerReplayResistant(msg, v, r, s, signer), "First signature should succeed");

        // Same signature with same nonce should fail
        vm.expectRevert("Need unique nonce");
        verifier.verifySignerReplayResistant(msg, v, r, s, signer);
    }

    function testReplayResistantSignatureBadS() public {
        uint256 message = 300;
        uint256 deadline = block.timestamp + 1 hours;
        uint256 nonce = 1;

        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01);
        bytes32 domainSeparator = verifier.i_domain_separator();
        bytes32 structHash = keccak256(
            abi.encode(verifier.REPLAY_RESISTANT_MESSAGE_TYPEHASH(), message, deadline, nonce)
        );
        bytes32 digest = keccak256(abi.encodePacked(prefix, eip712Version, domainSeparator, structHash));

        // Create signature with s > half order (malleable)
        uint256 maxS = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(PRIVATE_KEY, digest);

        // If s is not above threshold, make it so for this test
        bytes32 badS = bytes32(uint256(maxS) + 1);

        SignatureVerifier.ReplayResistantMessage memory msg = SignatureVerifier.ReplayResistantMessage({
            number: message,
            deadline: deadline,
            nonce: nonce
        });

        vm.expectRevert("bad s");
        verifier.verifySignerReplayResistant(msg, v, r, badS, signer);
    }

    /*//////////////////////////////////////////////////////////////
                  DOMAIN SEPARATOR TESTS
    //////////////////////////////////////////////////////////////*/

    function testDomainSeparatorIsSet() public {
        bytes32 domainSeparator = verifier.i_domain_separator();
        assertTrue(domainSeparator != bytes32(0), "Domain separator should not be zero");
    }

    function testMessageTypeHashIsSet() public {
        bytes32 typeHash = verifier.MESSAGE_TYPEHASH();
        assertTrue(typeHash != bytes32(0), "Message typehash should not be zero");
        assertEq(
            typeHash,
            keccak256("Message(uint256 number)"),
            "Message typehash mismatch"
        );
    }

    function testReplayResistantTypeHashIsSet() public {
        bytes32 typeHash = verifier.REPLAY_RESISTANT_MESSAGE_TYPEHASH();
        assertTrue(typeHash != bytes32(0), "Replay-resistant typehash should not be zero");
        assertEq(
            typeHash,
            keccak256("ReplayResistantMessage(uint256 number,uint256 deadline,uint256 nonce)"),
            "Replay-resistant typehash mismatch"
        );
    }

    /*//////////////////////////////////////////////////////////////
                  SIGNATURE MALLEABILITY TESTS
    //////////////////////////////////////////////////////////////*/

    function testSimpleSignatureReturnsZeroForInvalidSignature() public {
        uint256 message = 42;
        bytes32 messageHash = bytes32(message);

        // Invalid signature (all zeros)
        address recovered = verifier.getSignerSimple(message, 0, bytes32(0), bytes32(0));
        assertEq(recovered, address(0), "Invalid signature should return zero address");
    }

    function testEIP191ReturnsZeroForInvalidSignature() public {
        uint256 message = 100;

        address recovered = verifier.getSigner191(message, 0, bytes32(0), bytes32(0));
        assertEq(recovered, address(0), "Invalid EIP-191 signature should return zero address");
    }
}
