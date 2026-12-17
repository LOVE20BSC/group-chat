// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {GroupActionChatManagerBase} from "./GroupActionChatManagerBase.sol";

contract GroupActionGovManager is GroupActionChatManagerBase {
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
        return "ag";
    }

    function _isActionSenderAllowed(
        ManagedAction storage action,
        uint256 senderId
    ) internal view override returns (bool) {
        return _hasRecentActionVote(action.tokenAddress, action.actionId, senderId);
    }
}
