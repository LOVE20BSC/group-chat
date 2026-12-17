# 群聊模型

Group Chat 为成员提供公开的链上讨论空间。`GroupChat` 保存群聊配置和消息，按 Core 的阶段（`phase`）归档消息。群聊没有独立的轮次。行动群聊按治理轮查询投票记录，行动主群还可以按加入轮查询成员是否正在参与该行动。

## 身份与所有权

群聊使用 Core 的 MemberNFT。一份成员身份最多激活一个群聊，`groupId` 就是承载群聊的 NFT 编号。发言成员使用自己的身份编号 `senderId`，其 NFT 当前持有人提交消息。

群聊所有者是群聊 NFT 的当前持有人。群聊 NFT 转移后，配置控制权随之转移。管理员、成员名单、禁言和投票按身份编号记录，身份转移后的持有人承接相应身份的权限与状态。历史消息保留发言时的身份和地址。

## 两种管理方式

- **自管群聊**由群聊 NFT 持有人激活和配置。持有人可任命管理员、维护成员名单及人工禁言。
- **去中心化自治群聊**由 Manager 合约创建并持有群聊 NFT。发言资格按社区或行动规则计算，配置治理禁言来源后由成员加权投票决定禁言。Manager 不提供个人管理或任命管理员的入口。

两种方式共用 `GroupChat` 的消息能力。发言时，`GroupChat` 向**来源合约**查询发言资格和禁言状态，在消息写入前后调用相应的**插件**。自管群聊可以替换来源和插件，自治群聊的配置固定。各项接口见[发言来源与插件](03-post-sources-and-plugins.md)。

## 合约如何协作

以下两图以普通成员发言为例，箭头从调用方指向被调用方。两种群聊都可以配置发言前、发言后插件，图中只展开权限与来源的调用关系。

### 自管群聊如何使用名单

在这个例子中，身份在人工成员名单中，或在该链群中参与任一行动，均有发言资格。具备资格的身份仍须通过禁言检查。

```mermaid
flowchart LR
    Chat[GroupChat] -->|全体提及时查管理员| Admin[GroupAdmin]
    Chat -->|查发言资格| Scope[GroupJoinScopeSource]
    Scope -->|先查人工名单| Members[GroupMember]
    Scope -->|未在名单时查链群参与| Executor[GroupActionExecutor]
    Chat -->|查禁言状态| Ban[AdminBanSource]
    Ban -->|查人工禁言名单| List[GroupChatBanList]
```

若只按人工名单判断资格，可将资格来源换成 `GroupMemberScopeSource`。它只查询 `GroupMember`。名单由谁维护，见[权限与名单](02-group-permissions.md)。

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

这两条路径都用到 `Vote`。判断发言资格时，Manager 查成员近期是否给该行动投过票。计算禁言投票权重时，只看成员在当前治理轮投给该行动的票数。例如，上轮仍在近期投票窗口内，某成员上轮投过票、本轮尚未投票，就有发言资格，但禁言投票权重为零。

发言时，`GroupChat` 只读取已有的禁言结果。投票、撤票或刷新时，`GovVotedBanSource` 才向 Manager 查询所需权重。各类群聊的资格和权重见[自治群聊管理](04-autonomous-chat-managers.md)，投票如何影响禁言见[治理禁言](05-gov-voted-ban-source.md)。

群聊通过接口读取 Core 和 Action 的数据。群聊管理权限不授予治理、行动参与或验证权限。
