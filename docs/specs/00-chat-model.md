# 群聊模型

Group Chat 为成员提供公开的链上讨论空间。`GroupChat` 保存群聊配置，按 Core 的阶段（`phase`）归档消息。

## 身份与所有权

群聊使用 Core 的 MemberNFT。一份成员身份最多激活一个群聊，`groupId` 就是承载群聊的 NFT 编号。发言成员使用自己的身份编号 `senderId`，其 NFT 当前持有人提交消息。

群聊所有者是群聊 NFT 的当前持有人。群聊 NFT 转移后，配置控制权随之转移。管理员、成员名单、禁言和投票按身份编号记录，身份转移后的持有人承接相应身份的权限与状态。历史消息保留发言时的身份和地址。

## 两种管理方式

- **自管群聊**由群聊 NFT 持有人激活和配置。持有人可任命管理员、维护成员名单及人工禁言。
- **去中心化自治群聊**由 Manager 合约创建并持有群聊 NFT。发言资格按社区或行动规则计算，配置治理禁言来源后由成员加权投票决定禁言。Manager 不提供个人管理或任命管理员的入口。

发言时，`GroupChat` 向**来源合约**查询发言资格和禁言状态，在消息写入前后调用相应的**插件**。自管群聊可更换来源和插件，自治群聊的配置固定。

## 合约如何协作

图中箭头从调用方指向被调用方。完整发言流程见[发言来源与插件](03-post-sources-and-plugins.md)。

### 自管群聊如何使用名单

本例允许人工名单内的成员和正在该链群参与任一行动的成员发言，禁言者除外。

```mermaid
flowchart LR
    Chat[GroupChat] -->|全体提及时查管理员| Admin[GroupAdmin]
    Chat -->|查发言资格| Scope[GroupJoinScopeSource]
    Scope -->|先查人工名单| Members[GroupMember]
    Scope -->|未在名单时查链群参与| Executor[GroupActionExecutor]
    Chat -->|查禁言状态| Ban[AdminBanSource]
    Ban -->|查人工禁言名单| List[GroupChatBanList]
```

若只按人工名单判断资格，可改用 `GroupMemberScopeSource`。名单维护见[权限与名单](02-group-permissions.md)。

### 自治群聊如何使用治理禁言

以链群行动主群为例。`GroupActionMainManager` 持有群聊 NFT，同时提供发言资格和禁言投票权重。图中虚线表示处理禁言投票、撤票或刷新时的调用。

```mermaid
flowchart TD
    Chat[GroupChat] -->|查发言资格| Manager[GroupActionMainManager]
    Chat -->|读已记录的禁言结果| Ban[GovVotedBanSource]
    Ban -.->|查禁言投票权重| Manager
    Manager -->|近期| Votes[Vote]
    Manager -->|近期未投票时查行动参与| Executor[该提案的执行器]
    Manager -.->|当轮| Votes
    Manager -.->|查社区总治理权| Stake[Stake]
```

发言时只读取已有的禁言结果。各类群聊的资格和权重见[自治群聊管理](04-autonomous-chat-managers.md)，禁言结果如何更新见[治理禁言](05-gov-voted-ban-source.md)。
