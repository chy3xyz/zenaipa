# 流式聊天接入契约(Streaming Chat)

> 状态:**已落地**。zenaipa 的 AI 助手在 `Accept: text/event-stream` 时走后端 SSE，
> 前端按事件做推理链展示和打字机效果；不支持流式时回退到一次性 JSON。
>
> 流式只改变增量推送。工具决策仍使用聚合后的完整响应，与非流式路径一致。
> 依赖版本以仓库当前的 zmodu pin 为准，见 [`build.zig.zon`](../build.zig.zon)。

## 契约(SSE 事件流)

`POST /api/v1/ai/sessions/{id}/chat` 的请求体仍是 `{ content }`。只有请求头精确等于 `Accept: text/event-stream` 时，响应才是 SSE：

```
Content-Type: text/event-stream

event: reasoning
data: <思考链增量片段>

event: delta
data: <正文增量片段>

event: done
data: {"answer":"<完整回答>","reasoning_content":"<完整推理>","budget_exhausted":false}

event: error
data: AI 服务调用失败
```

- `done` 携带完整结果。助手消息在服务端落库，前端用 `done` 结束这一轮展示。
- 调用失败时发送 `error`，文案是通用提示，具体错误只写服务端日志。
- 不带该 `Accept` 头时，接口仍返回原来的 JSON 信封。

## 当前实现

- 后端：[`src/modules/ai/api.zig`](../src/modules/ai/api.zig) 在流式请求里用 `SseWriter` 推送 `reasoning` 和 `delta`，结束后发送 `done`。聊天编排在模块根 `service.zig`。
- 前端：[`web/src/pages/AiChat.tsx`](../web/src/pages/AiChat.tsx) 用 `fetch` 读取流，实时追加推理和正文。响应不是 SSE 时，走一次性 JSON。
- 配额、熔断、消息落库和 `touchSession` 与非流式路径共用。

改事件名或前端消费方式时，保持 `reasoning`、`delta`、`done`、`error` 这组名字，并跑 `zig build test`。
