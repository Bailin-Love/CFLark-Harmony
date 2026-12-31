# 发布前检查清单（CFLark）

发布 Release 或更新源码包前，以下每项都必须确认：

1. **只发布未签名包**
   - `.app`：复制 `build/outputs/default/CFLark-Harmony-default-unsigned.app`，不要使用 `*-signed.app`。
   - `.hap`：复制 `entry/build/default/outputs/default/entry-default-unsigned.hap`，不要使用 `*-signed.hap`。
   - 发布前用压缩工具或脚本确认产物中不含签名块（文件名带 `unsigned`，大小与签名产物不同）。
2. **源码与文档脱敏**
   - `build-profile.json5` 不得出现 `signingConfigs`、`certpath`、`storeFile`、`profile`、`keyPassword`、`storePassword` 或本机绝对路径/用户名。
   - 发布说明与 README 不得出现真机序列号、账号、邮箱、个人域名、订阅地址、Token、API Key 或本机路径；验证设备统一写成“平板真机（分辨率）”。
   - 截图中的域名、密码、URL 必须是示例值（如 `edgetunnel.example.com`），不得出现真实个人配置。
   - 源码包只含源码与公开文档；不要打入 `packages/` 下旧安装包、`build/` 产物、本地证书或 `.secrets`。
3. **检查方法**
   - 在仓库根目录执行 `git grep -n -I -E "signingConfig|keyPassword|storePassword|certpath|C:\\\\Users|storeFile|设备序列号|ghp_|github_pat" -- .`，应当无命中（代码中的普通 `password` 表单字段除外）。
   - 解压源码包后重复上述搜索，并检查截图。
   - 解压 `.app` 检查内部 HAP 名称与来源，确认使用 `unsigned` 构建产物。
4. **源码包打包**
   - 从已核对的工作树打包，排除 `packages/`、`build/`、`entry/build/`、`.git/` 与本地签名配置。
5. **仓库历史**
   - 若历史提交曾包含签名配置或设备序列号，新提交不等于历史已清除；需评估重写历史并轮换相关凭据，不能仅依赖删除文件。
