// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

/// @notice Standard Drosera response contract interface
interface ResponseTrap {
    function shouldRespond(address from, address to, uint256 amount) external view returns (bool);
    function collect(address from, address to, uint256 amount) external view returns (bytes memory);
}

/// @title Bridge Monitor Trap
/// @notice Watches bridge transfers and alerts Drosera
contract BridgeMonitorTrap is ResponseTrap {
    // Simple condition: respond if amount > 1000 tokens
    function shouldRespond(address from, address to, uint256 amount) external pure override returns (bool) {
        return amount > 1000;
    }

    // Return a human-readable alert
    function collect(address from, address to, uint256 amount) external pure override returns (bytes memory) {
        return abi.encodePacked("Bridge alert: ", toAsciiString(from), " -> ", toAsciiString(to), " amt: ", uintToString(amount));
    }

    // --- Helpers for string formatting ---

    function toAsciiString(address x) internal pure returns (string memory) {
        bytes memory s = new bytes(40);
        for (uint i = 0; i < 20; i++) {
            bytes1 b = bytes1(uint8(uint(uint160(x)) / (2**(8*(19 - i)))));
            bytes1 hi = bytes1(uint8(b) / 16);
            bytes1 lo = bytes1(uint8(b) - 16 * uint8(hi));
            s[2*i] = char(hi);
            s[2*i+1] = char(lo);
        }
        return string(abi.encodePacked("0x", s));
    }

    function char(bytes1 b) internal pure returns (bytes1 c) {
        if (uint8(b) < 10) return bytes1(uint8(b) + 0x30);
        else return bytes1(uint8(b) + 0x57);
    }

    function uintToString(uint v) internal pure returns (string memory str) {
        if (v == 0) return "0";
        uint maxlength = 100;
        bytes memory reversed = new bytes(maxlength);
        uint i = 0;
        while (v != 0) {
            uint remainder = v % 10;
            v = v / 10;
            reversed[i++] = bytes1(uint8(48 + remainder));
        }
        bytes memory s = new bytes(i);
        for (uint j = 0; j < i; j++) {
            s[j] = reversed[i - j - 1];
        }
        str = string(s);
    }
}

