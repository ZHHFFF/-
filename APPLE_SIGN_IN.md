# Apple 登录评估

拾音播客 1.2.1 的 Android 安装包使用访客模式。发现、搜索、RSS、播放、逐字稿、收藏和推荐均可直接使用。界面没有登录入口。关注、收藏、进度和兴趣由本机管理，当前没有账号服务和 Apple Podcasts 资料同步。

## 上线 Apple 登录前需要的配置

| 缺少的项目 | 需要准备 |
| --- | --- |
| Apple Developer 团队 | 有权限配置 Certificates, Identifiers & Profiles 的团队及 Team ID |
| 主 App ID | 所属团队启用 Sign in with Apple 能力及相应 entitlement 的主 App ID。Apple 的配置指南还列出已在 App Store 上使用 Sign in with Apple 的现有应用这一前提。当前未提供符合条件的 Apple 平台应用 |
| Services ID | 在同一团队注册独立 Services ID，关联上述主 App ID，作为 Android 浏览器授权流程的 client ID |
| HTTPS 回调 | 团队控制的域名和已登记的完整 HTTPS return URL，含主机和路径。服务端接收 Apple 的授权响应，Android 再以安全交接取回本应用登录状态 |
| 服务端密钥与授权验证 | 关联主 App ID 的 Sign in with Apple 私钥和 Key ID。私钥只存服务端秘密管理设施，用于签发短期 client-secret JWT。服务端处理授权码交换、会话、刷新凭据及撤销 |

服务端生成一次性的 state 和 nonce，将它们绑定到短期授权事务，并在回调验证和消耗，防止串线和重放。服务端使用 Apple 公钥验证身份令牌签名，检查发行者、Services ID 对应的受众、有效期和 nonce。授权码、令牌和登录会话经 HTTPS 处理，私钥、client secret、刷新令牌与 Apple 身份令牌不得进入 APK、公开仓库或日志。只有账号能力、回调和服务端完成验证之后，才启用应用登录入口。

公开 Apple iTunes 搜索和榜单与身份验证是各自独立的功能。即使未来接入 Apple 登录，Apple Podcasts 的订阅、收藏和播放历史同步仍需另行核实官方接口和授权，当前不实现。

[Apple 环境配置](https://developer.apple.com/documentation/signinwithapple/configuring-your-environment-for-sign-in-with-apple) · [Web 与其他平台注册](https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web/) · [用户验证](https://developer.apple.com/documentation/signinwithapple/verifying-a-user) · [授权码和令牌](https://developer.apple.com/documentation/signinwithapplerestapi/generate-and-validate-tokens)
