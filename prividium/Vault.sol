// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;
contract Vault {
    mapping(address => uint256) private bal;
    function set(address who, uint256 v) external { bal[who] = v; }
    function balanceOf(address who) external view returns (uint256) { return bal[who]; }
    function secret() external pure returns (uint256) { return 42; }
    function other() external pure returns (uint256) { return 7; }
}
