// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

library ECDSALib {
    uint256 internal constant _HALF_ORDER =
        0x7fffffffffffffffffffffffffffffff5d576e7357a4501ddfe92f46681b20a0;

    function tryRecover(
        bytes32 digest,
        bytes memory signature
    ) internal pure returns (address recovered, bool success) {
        if (signature.length != 65) {
            return (address(0), false);
        }

        bytes32 r;
        bytes32 s;
        uint8 v;

        assembly {
            r := mload(add(signature, 0x20))
            s := mload(add(signature, 0x40))
            v := byte(0, mload(add(signature, 0x60)))
        }

        if (uint256(s) > _HALF_ORDER || (v != 27 && v != 28)) {
            return (address(0), false);
        }

        recovered = ecrecover(digest, v, r, s);
        success = recovered != address(0);
    }
}

