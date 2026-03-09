// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library MerkleProofLib {
    function verifyCalldata(
        bytes32[] calldata proof,
        bytes32 root,
        bytes32 leaf
    ) internal pure returns (bool) {
        return processProofCalldata(proof, leaf) == root;
    }

    function processProofCalldata(
        bytes32[] calldata proof,
        bytes32 leaf
    ) internal pure returns (bytes32 computedHash) {
        computedHash = leaf;

        for (uint256 i = 0; i < proof.length; ++i) {
            computedHash = _hashPair(computedHash, proof[i]);
        }
    }

    function hashPair(bytes32 left, bytes32 right) internal pure returns (bytes32) {
        return _hashPair(left, right);
    }

    function _hashPair(bytes32 left, bytes32 right) private pure returns (bytes32) {
        return left < right
            ? keccak256(abi.encodePacked(left, right))
            : keccak256(abi.encodePacked(right, left));
    }
}

