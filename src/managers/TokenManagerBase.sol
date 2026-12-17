// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {ManagerBase} from "./ManagerBase.sol";
import {IStake} from "@core/interfaces/IStake.sol";
import {ILaunch} from "@core/interfaces/ILaunch.sol";

abstract contract TokenManagerBase is ManagerBase {
    constructor(
        address groupChatAddress,
        address banSourceAddress,
        address beforePostPluginAddress,
        address afterPostPluginAddress,
        address voteAddress
    ) ManagerBase(
        groupChatAddress,
        banSourceAddress,
        beforePostPluginAddress,
        afterPostPluginAddress,
        voteAddress
    ) {}

    function totalVoteWeight(uint256 groupId) external view returns (uint256) {
        address tokenAddress = _managedTokenAddress(groupId);
        if (tokenAddress == address(0)) {
            return 0;
        }
        return IStake(STAKE_ADDRESS).totalGovPower(tokenAddress, currentPhase());
    }

    function _managedTokenAddress(uint256 groupId) internal view virtual returns (address);

    function _checkLOVE20Token(address tokenAddress) internal view {
        if (tokenAddress.code.length == 0 || !ILaunch(LAUNCH_ADDRESS).isLOVE20Token(tokenAddress)) {
            revert TokenNotLOVE20(tokenAddress);
        }
    }
}
