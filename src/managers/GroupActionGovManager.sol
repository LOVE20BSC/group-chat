// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {GroupActionChatManagerBase} from "./GroupActionChatManagerBase.sol";

contract GroupActionGovManager is GroupActionChatManagerBase {
    constructor(
        address groupChatAddress,
        address banSourceAddress,
        address beforePostPluginAddress,
        address afterPostPluginAddress,
        address voteAddress,
        address groupActionExecutorAddress,
        uint256 recentRounds
    )
        GroupActionChatManagerBase(
            groupChatAddress,
            banSourceAddress,
            beforePostPluginAddress,
            afterPostPluginAddress,
            voteAddress,
            groupActionExecutorAddress,
            recentRounds
        )
    {}

    function _typeCode() internal pure override returns (string memory) {
        return "ag";
    }

    function _isActionSenderAllowed(
        address tokenAddress,
        uint256 actionId,
        uint256 senderId
    ) internal view override returns (bool) {
        return _hasRecentActionVote(tokenAddress, actionId, senderId);
    }
}
