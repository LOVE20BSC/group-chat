// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IGroupActionExecutor} from "@action/interfaces/IGroupActionExecutor.sol";
import {GroupActionChatManagerBase} from "./GroupActionChatManagerBase.sol";

contract GroupActionMainManager is GroupActionChatManagerBase {
    constructor(
        address groupChatAddress,
        address banSourceAddress,
        address beforePostPluginAddress,
        address afterPostPluginAddress,
        uint256 recentRounds
    )
        GroupActionChatManagerBase(
            groupChatAddress,
            banSourceAddress,
            beforePostPluginAddress,
            afterPostPluginAddress,
            recentRounds
        )
    {}

    function _typeCode() internal pure override returns (string memory) {
        return "am";
    }

    function _isActionSenderAllowed(
        uint256 groupId,
        address tokenAddress,
        uint256 actionId,
        uint256 senderId
    ) internal view override returns (bool) {
        return _hasRecentActionVote(tokenAddress, actionId, senderId)
            || IGroupActionExecutor(_managedActionByGroupId[groupId].executorAddress).isJoined(
                tokenAddress, actionId, senderId
            );
    }
}
