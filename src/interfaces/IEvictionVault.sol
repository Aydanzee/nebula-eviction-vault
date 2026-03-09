// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IEvictionVault {
    struct Transaction {
        address to;
        uint256 value;
        bytes data;
        bool executed;
        uint256 confirmations;
        uint256 submissionTime;
        uint256 executionTime;
    }

    error AlreadyConfirmed(uint256 txId, address owner);
    error AlreadyExecuted(uint256 txId);
    error ClaimAlreadyMade(address account);
    error EtherTransferFailed(address recipient, uint256 amount);
    error InsufficientBalance(address account, uint256 requested, uint256 available);
    error InvalidOwners();
    error InvalidProof();
    error InvalidThreshold(uint256 threshold, uint256 ownerCount);
    error NotOwner(address account);
    error OnlyVault();
    error TimelockNotReady(uint256 txId, uint256 currentTime, uint256 executionTime);
    error TransactionDoesNotExist(uint256 txId);
    error TransactionExecutionFailed(uint256 txId);
    error VaultPaused();
    error ZeroAddressRecipient();
    error ZeroAddressOwner();
    error ZeroAddressTarget();

    event Claim(address indexed claimant, uint256 amount);
    event Confirmation(
        uint256 indexed txId,
        address indexed owner,
        uint256 confirmations,
        uint256 executionTime
    );
    event Deposit(address indexed depositor, uint256 amount);
    event EmergencyWithdrawal(address indexed recipient, uint256 amount);
    event Execution(uint256 indexed txId, address indexed executor);
    event MerkleRootSet(bytes32 indexed newRoot);
    event PauseStateChanged(bool paused);
    event Submission(
        uint256 indexed txId,
        address indexed proposer,
        address indexed to,
        uint256 value,
        bytes data,
        uint256 executionTime
    );
    event Withdrawal(address indexed withdrawer, uint256 amount);

    function claim(bytes32[] calldata proof, uint256 amount) external;
    function confirmTransaction(uint256 txId) external;
    function deposit() external payable;
    function emergencyWithdrawAll(address payable recipient) external;
    function executeTransaction(uint256 txId) external returns (bytes memory result);
    function getTransaction(uint256 txId) external view returns (Transaction memory);
    function pause() external;
    function setMerkleRoot(bytes32 root) external;
    function submitTransaction(
        address to,
        uint256 value,
        bytes calldata data
    ) external returns (uint256 txId);
    function unpause() external;
    function verifySignature(
        address signer,
        bytes32 messageHash,
        bytes memory signature
    ) external pure returns (bool);
    function withdraw(uint256 amount) external;
}
