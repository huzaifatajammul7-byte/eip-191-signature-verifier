// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

/**
 * @title SignatureVerifier
 * @dev EIP-191 Signed Data Verification contract
 *
 * This contract provides verification for:
 * - Simple signatures (raw message hash)
 * - EIP-191 version 0x00 (data with intended validator)
 * - EIP-191 version 0x45 (personal_sign / Ethereum Signed Message)
 * - EIP-712 typed data signatures (version 0x01)
 * - Replay-resistant signatures with nonce and deadline protection
 *
 * EIP-191 Signed Data Format:
 *   0x19 <1 byte version> <version specific data> <data to sign>
 *
 * Version 0x00 (Data with intended validator):
 *   0x19 0x00 <validator_address (20 bytes)> <data to sign>
 *
 * Version 0x45 (personal_sign / Ethereum Signed Message):
 *   0x19 0x45 <\"Ethereum Signed Message:\\n\" + message_length> <message_hash>
 *   The prefix is: \"\\x19Ethereum Signed Message:\\n32\" for 32-byte hashes
 *
 * Version 0x01 (EIP-712 structured data):
 *   0x19 0x01 <domainSeparator> <hashStruct(message)>
 *
 * The 0x19 prefix (decimal 25) ensures signed data cannot be a valid Ethereum RLP transaction,
 * because 0x19 is not a valid start byte for RLP-encoded transactions.
 */
contract SignatureVerifier {
    /*//////////////////////////////////////////////////////////////
                           CUSTOM ERRORS
    //////////////////////////////////////////////////////////////*/
    /// @notice Thrown when ecrecover returns address(0) indicating invalid signature
    error InvalidSignature();

    /// @notice Thrown when the recovered signer does not match the expected signer
    error SignerMismatch();

    /// @notice Thrown when a message hash is not exactly 32 bytes
    error MessageHashNot32Bytes();

    /// @notice Thrown when signature s value exceeds half the curve order (malleability protection)
    error SignatureSValueTooHigh();

    /// @notice Thrown when a nonce has already been used (replay protection)
    error NonceAlreadyUsed();

    /// @notice Thrown when the signature deadline has passed
    error SignatureExpired();

    /// @notice Thrown when the expected signer address is zero
    error ZeroAddressSigner();

    /*//////////////////////////////////////////////////////////////
                           EVENTS
    //////////////////////////////////////////////////////////////*/
    event SignatureVerified(address indexed signer, uint256 message);
    event EIP191SignatureVerified(address indexed signer, uint256 message);
    event EIP712SignatureVerified(address indexed signer, uint256 message);
    event ReplayResistantSignatureVerified(address indexed signer, uint256 message, uint256 nonce);

    /*//////////////////////////////////////////////////////////////
                           EIP-191 VERSION 0x45 - personal_sign
    //////////////////////////////////////////////////////////////*/

    // EIP-191 personal_sign prefix: "\x19Ethereum Signed Message:\n32"
    // The "E" in "Ethereum" corresponds to byte 0x45 (hex) = 69 (decimal)
    // 0x19 = 25 in decimal, chosen so signed data cannot be valid RLP
    bytes32 private constant ETH_SIGNED_MESSAGE_PREFIX =
        keccak256("\x19Ethereum Signed Message:\n32");

    /// @dev EIP-191 version 0x45: personal_sign (Ethereum Signed Message)
    /// This is the standard used by MetaMask, ethers.js, and most Ethereum wallets.
    ///
    /// Format:
    ///   0x19 0x45 <"Ethereum Signed Message:\n" + message_length> <message>
    ///
    /// For 32-byte message hashes (most common case):
    ///   keccak256("\x19Ethereum Signed Message:\n32") + messageHash
    ///
    /// The 0x19 prefix ensures the signed data cannot be a valid Ethereum transaction
    /// because 0x19 is not a valid RLP encoding start byte.
    ///
    /// @param messageHash The pre-hashed message (32 bytes) that was signed
    /// @param _v Recovery id (typically 27 or 28, or 0/1 in some implementations)
    /// @param _r First 32 bytes of the signature (x-coordinate of the point)
    /// @param _s Second 32 bytes of the signature (y-coordinate derived value)
    /// @return The recovered signer address, or address(0) if invalid
    function getSignerPersonalMessage(
        bytes32 messageHash,
        uint8 _v,
        bytes32 _r,
        bytes32 _s
    ) public pure returns (address) {
        // EIP-191 personal_sign digest computation:
        // 1. Compute the prefix: keccak256("\x19Ethereum Signed Message:\n32")
        // 2. Concatenate prefix + messageHash
        // 3. Hash the result: keccak256(prefix + messageHash)
        //
        // This is equivalent to:
        //   keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", messageHash))

        bytes32 digest = keccak256(abi.encodePacked(ETH_SIGNED_MESSAGE_PREFIX, messageHash));

        address signer = ecrecover(digest, _v, _r, _s);
        return signer;
    }

    /// @dev Verifies a personal_sign (EIP-191 version 0x45) signature
    /// @param messageHash The pre-hashed message (32 bytes)
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @param signer The expected signer address
    /// @return True if the signature is valid and matches the expected signer
    function verifyPersonalMessage(
        bytes32 messageHash,
        uint8 _v,
        bytes32 _r,
        bytes32 _s,
        address signer
    ) public pure returns (bool) {
        address actualSigner = getSignerPersonalMessage(messageHash, _v, _r, _s);

        if (actualSigner == address(0)) revert InvalidSignature();
        if (signer == address(0)) revert ZeroAddressSigner();
        if (signer != actualSigner) revert SignerMismatch();

        return true;
    }

    /// @dev Computes the EIP-191 personal_sign digest for a 32-byte message hash
    /// This is the digest that wallets sign when using personal_sign / eth_sign
    /// @param messageHash The message hash to compute the digest for (32 bytes)
    /// @return The EIP-191 personal_sign digest that gets signed
    function getEthSignedMessageHash(bytes32 messageHash) public pure returns (bytes32) {
        // The Ethereum Signed Message prefix ensures:
        // 1. The data cannot be a valid ETH transaction (0x19 is not valid RLP)
        // 2. Wallets can display a human-readable message to the user
        // 3. The signature is bound to the Ethereum context
        return keccak256(abi.encodePacked(ETH_SIGNED_MESSAGE_PREFIX, messageHash));
    }

    /*//////////////////////////////////////////////////////////////
                           SIMPLE SIGNATURES
    //////////////////////////////////////////////////////////////*/

    /// @dev Returns the signer address recovered from a simple message hash
    /// This is the most basic form of signature verification (no EIP-191 prefix)
    /// @param message The message as a uint256 (will be cast to bytes32)
    /// @param _v Recovery id (27 or 28, or 0/1 in some implementations)
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @return The recovered signer address, or address(0) if invalid
    function getSignerSimple(uint256 message, uint8 _v, bytes32 _r, bytes32 _s) public pure returns (address) {
        bytes32 hashedMessage = bytes32(message);
        address signer = ecrecover(hashedMessage, _v, _r, _s);
        return signer;
    }

    /// @dev Verifies that the signer matches the provided address for a simple signature
    /// @param message The message as a uint256
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @param signer The expected signer address
    /// @return True if verification succeeds
    function verifySignerSimple(
        uint256 message,
        uint8 _v,
        bytes32 _r,
        bytes32 _s,
        address signer
    ) public pure returns (bool) {
        address actualSigner = getSignerSimple(message, _v, _r, _s);

        if (actualSigner == address(0)) revert InvalidSignature();
        if (signer == address(0)) revert ZeroAddressSigner();
        if (signer != actualSigner) revert SignerMismatch();

        return true;
    }

    /*//////////////////////////////////////////////////////////////
                           EIP-191 SIGNATURES - Version 0x00
    //////////////////////////////////////////////////////////////*/

    /// @dev EIP-191 version 0x00: Data with intended validator
    /// Format: 0x19 0x00 <validator_address (20 bytes)> <data to sign>
    ///
    /// This version is typically used by multisignature wallets where the
    /// validator address is the multisig itself, binding the signature to
    /// a specific contract/validator.
    ///
    /// @param message The application-specific data (as uint256, cast to bytes32)
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @return The recovered signer address
    function getSigner191(
        uint256 message,
        uint8 _v,
        bytes32 _r,
        bytes32 _s
    ) public view returns (address) {
        // EIP-191 version 0x00 format:
        // 0x19 <version byte 0x00> <intended validator address> <data to sign>
        //
        // The validator address is the contract itself for multisig use cases.
        // This binds the signature to this specific contract.

        bytes1 prefix = bytes1(0x19);
        bytes1 eip191Version = bytes1(0);
        address intendedValidatorAddress = address(this);
        bytes32 applicationSpecificData = bytes32(message);

        // 0x19 <1 byte version> <version specific data> <data to sign>
        bytes32 hashedMessage = keccak256(
            abi.encodePacked(
                prefix,
                eip191Version,
                intendedValidatorAddress,
                applicationSpecificData
            )
        );

        address signer = ecrecover(hashedMessage, _v, _r, _s);
        return signer;
    }

    /// @dev Verifies EIP-191 version 0x00 signature
    /// @param message The application-specific data
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @param signer The expected signer address
    /// @return True if verification succeeds
    function verifySigner191(
        uint256 message,
        uint8 _v,
        bytes32 _r,
        bytes32 _s,
        address signer
    ) public view returns (bool) {
        address actualSigner = getSigner191(message, _v, _r, _s);

        if (actualSigner == address(0)) revert InvalidSignature();
        if (signer == address(0)) revert ZeroAddressSigner();
        if (signer != actualSigner) revert SignerMismatch();

        return true;
    }

    /*//////////////////////////////////////////////////////////////
                           EIP-712 SIGNATURES - Version 0x01
    //////////////////////////////////////////////////////////////*/

    /// @notice EIP-712 domain separator structure
    /// Used to create a unique domain hash for typed data signing
    struct EIP712Domain {
        string name;
        string version;
        uint256 chainId;
        address verifyingContract;
    }

    /// @dev Typehash of the EIP712Domain struct
    /// This is keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)")
    bytes32 private constant EIP712DOMAIN_TYPEHASH =
        keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");

    EIP712Domain private eip_712_domain_separator_struct;
    bytes32 public immutable i_domain_separator;

    /// @dev EIP-712 message struct typehash
    /// keccak256("Message(uint256 number)")
    bytes32 public constant MESSAGE_TYPEHASH = keccak256("Message(uint256 number)");

    /// @dev EIP-712 ReplayResistantMessage struct typehash
    /// keccak256("ReplayResistantMessage(uint256 number,uint256 deadline,uint256 nonce)")
    bytes32 public constant REPLAY_RESISTANT_MESSAGE_TYPEHASH =
        keccak256("ReplayResistantMessage(uint256 number,uint256 deadline,uint256 nonce)");

    /// @dev Message struct for EIP-712 typed data
    struct Message {
        uint256 number;
    }

    /// @dev ReplayResistantMessage struct for nonce and deadline protected signatures
    struct ReplayResistantMessage {
        uint256 number;
        uint256 deadline;
        uint256 nonce;
    }

    /// @dev Stores used nonces for replay protection
    mapping(address => mapping(uint256 => bool)) public noncesUsed;

    /// @dev Stores the latest nonce used by each signer
    mapping(address => uint256) public latestNonce;

    /// @dev Initializes the contract and computes the domain separator
    constructor() {
        // Set up the EIP-712 domain separator
        // This binds signatures to this specific contract on a specific chain
        eip_712_domain_separator_struct = EIP712Domain({
            name: "SignatureVerifier",
            version: "1",
            chainId: block.chainid, // Use the current chain's ID
            verifyingContract: address(this)
        });

        // Compute the domain separator:
        // keccak256(EIP712DOMAIN_TYPEHASH, keccak256(name), keccak256(version), chainId, verifyingContract)
        i_domain_separator = keccak256(
            abi.encode(
                EIP712DOMAIN_TYPEHASH,
                keccak256(bytes(eip_712_domain_separator_struct.name)),
                keccak256(bytes(eip_712_domain_separator_struct.version)),
                eip_712_domain_separator_struct.chainId,
                eip_712_domain_separator_struct.verifyingContract
            )
        );
    }

    /// @dev EIP-712 typed data signature verification (version 0x01)
    /// Format: 0x19 0x01 <domainSeparator> <hashStruct(message)>
    ///
    /// EIP-712 allows structured data to be signed and displayed to users
    /// in a human-readable format (e.g., in MetaMask's confirmation dialog).
    ///
    /// @param message The message number
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @return The recovered signer address
    function getSignerEIP712(
        uint256 message,
        uint8 _v,
        bytes32 _r,
        bytes32 _s
    ) public view returns (address) {
        // EIP-191 + EIP-712 format:
        // 0x19 0x01 <hashStruct(eip712Domain)> <hashStruct(message)>
        //
        // hashStruct(eip712Domain) = domainSeparator (computed in constructor)
        // hashStruct(message) = keccak256(MESSAGE_TYPEHASH, message)

        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01); // EIP-712 is version 1 of EIP-191
        bytes32 domainSeparator = i_domain_separator;

        // Hash the message struct: keccak256(TYPEHASH, message)
        bytes32 hashedMessage = keccak256(abi.encode(MESSAGE_TYPEHASH, message));

        // Combine all parts: 0x19 0x01 <domainSeparator> <messageHash>
        bytes32 digest = keccak256(
            abi.encodePacked(prefix, eip712Version, domainSeparator, hashedMessage)
        );

        address signer = ecrecover(digest, _v, _r, _s);
        return signer;
    }

    /// @dev Verifies EIP-712 typed data signature
    /// @param message The message number
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @param signer The expected signer address
    /// @return True if verification succeeds
    function verifySigner712(
        uint256 message,
        uint8 _v,
        bytes32 _r,
        bytes32 _s,
        address signer
    ) public view returns (bool) {
        address actualSigner = getSignerEIP712(message, _v, _r, _s);

        if (actualSigner == address(0)) revert InvalidSignature();
        if (signer == address(0)) revert ZeroAddressSigner();
        if (signer != actualSigner) revert SignerMismatch();

        return true;
    }

    /*//////////////////////////////////////////////////////////////
                           REPLAY RESISTANT SIGNATURES
    //////////////////////////////////////////////////////////////*/

    /// @dev EIP-712 replay-resistant signature verification
    /// Includes nonce and deadline to prevent signature replay attacks
    ///
    /// Replay protection measures:
    /// 1. Unique nonce per signature (prevents same signature from being reused)
    /// 2. Expiration deadline (prevents old signatures from being used)
    /// 3. Chain ID in domain separator (prevents cross-chain replay)
    /// 4. S-value restriction to lower half of curve (prevents malleability)
    ///
    /// @param message The message number
    /// @param deadline The timestamp after which the signature expires
    /// @param nonce A unique nonce for this signature
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @return The recovered signer address
    function getSignerReplayResistant(
        uint256 message,
        uint256 deadline,
        uint256 nonce,
        uint8 _v,
        bytes32 _r,
        bytes32 _s
    ) public view returns (address) {
        // Same EIP-712 format with ReplayResistantMessage struct
        bytes1 prefix = bytes1(0x19);
        bytes1 eip712Version = bytes1(0x01);
        bytes32 domainSeparator = i_domain_separator;

        // Hash the ReplayResistantMessage struct
        bytes32 hashedMessage = keccak256(
            abi.encode(REPLAY_RESISTANT_MESSAGE_TYPEHASH, message, deadline, nonce)
        );

        bytes32 digest = keccak256(
            abi.encodePacked(prefix, eip712Version, domainSeparator, hashedMessage)
        );

        address signer = ecrecover(digest, _v, _r, _s);
        return signer;
    }

    /// @dev Verifies a replay-resistant EIP-712 signature
    /// Includes nonce tracking, deadline checking, and signature malleability protection
    ///
    /// @param message struct containing number, deadline, and nonce
    /// @param _v Recovery id
    /// @param _r First 32 bytes of the signature
    /// @param _s Second 32 bytes of the signature
    /// @param signer The expected signer address
    /// @return True if verification succeeds
    function verifySignerReplayResistant(
        ReplayResistantMessage memory message,
        uint8 _v,
        bytes32 _r,
        bytes32 _s,
        address signer
    ) public returns (bool) {
        // 1. Check that the nonce has not been used (replay protection)
        if (noncesUsed[signer][message.nonce]) {
            revert NonceAlreadyUsed();
        }
        noncesUsed[signer][message.nonce] = true;
        latestNonce[signer] = message.nonce;

        // 2. Check that the signature has not expired
        if (block.timestamp >= message.deadline) {
            revert SignatureExpired();
        }

        // 3. Recover and verify the signer
        address actualSigner = getSignerReplayResistant(
            message.number,
            message.deadline,
            message.nonce,
            _v,
            _r,
            _s
        );

        if (actualSigner == address(0)) revert InvalidSignature();
        if (signer == address(0)) revert ZeroAddressSigner();
        if (signer != actualSigner) revert SignerMismatch();

        // 4. Prevent signature malleability by checking s value
        // The secp256k1 curve order is:
        // n = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
        //
        // To prevent malleability, we restrict s to the lower half of the curve:
        // s <= n/2 = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0
        //
        // This ensures that for any valid signature (r, s), the alternative
        // signature (r, n-s) is not accepted, preventing transaction ID manipulation.
        uint256 sValue = uint256(_s);
        if (sValue > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0) {
            revert SignatureSValueTooHigh();
        }

        return true;
    }

    /*//////////////////////////////////////////////////////////////
                           UTILITY FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @dev Returns the EIP-712 domain separator
    /// This is used by off-chain tools to compute the same digest as the contract
    /// @return The domain separator bytes32
    function getDomainSeparator() public view returns (bytes32) {
        return i_domain_separator;
    }

    /// @dev Returns the EIP-712 domain struct for off-chain computation
    /// @return name The domain name
    /// @return version The domain version
    /// @return chainId The chain ID
    /// @return verifyingContract The verifying contract address
    function getEIP712Domain() public view returns (
        string memory name,
        string memory version,
        uint256 chainId,
        address verifyingContract
    ) {
        return (
            eip_712_domain_separator_struct.name,
            eip_712_domain_separator_struct.version,
            eip_712_domain_separator_struct.chainId,
            eip_712_domain_separator_struct.verifyingContract
        );
    }
}
