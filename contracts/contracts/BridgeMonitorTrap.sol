// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

interface IResponse {
    function respond(address bridgeAddr) external;
}

contract BridgeMonitorTrap {
    address public bridge;
    address public responseContract;

    constructor(address _bridge, address _responseContract) {
        bridge = _bridge;
        responseContract = _responseContract;
    }

    /// @notice Decides whether the trap should fire
    function shouldRespond(address from, address to, uint256 amount) external view returns (bool) {
        // Simple rule: fire if transfer amount exceeds threshold
        return amount > 100 ether;
    }

    /// @notice Collects data to send to the response contract
    function collect(address from, address to, uint256 amount) external view returns (bytes memory) {
        return abi.encode(bridge);
    }
}
