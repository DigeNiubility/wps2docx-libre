# WPS to DOCX 转换微服务

基于 LibreOffice 的无头文档转换服务，支持将 `.wps` 文件转换为 `.docx` 格式。

## 快速启动

```bash
# 构建并启动
docker compose up -d

# 查看实际映射的端口
docker compose port wps2docx 8000
# 输出示例：0.0.0.0:52731
```

## 测试接口

```bash
# 1. 先查看实际端口
PORT=$(docker compose port wps2docx 8000 | cut -d: -f2)

# 2. 健康检查
curl http://localhost:$PORT/health

# 3. 查看服务端口
curl http://localhost:$PORT/port

# 4. 转换文件（将 test.wps 替换为你的文件）
curl -X POST http://localhost:$PORT/convert \
  -F "file=@test.wps" \
  -o output.docx
```

## API 说明

| 方法 | 路径 | 说明 |
|------|------|------|
| GET | `/health` | 健康检查 |
| GET | `/port` | 查看监听端口 |
| POST | `/convert` | 上传 WPS 文件，返回 DOCX |

### /convert 请求格式

- `Content-Type: multipart/form-data`
- 字段名：`file`
- 文件限制：最大 100 MB
- 超时时间：60 秒

## 多架构构建

```bash
# 同时构建 amd64 和 arm64（需要先创建 buildx 实例）
docker buildx build --platform linux/amd64,linux/arm64 \
  -t wps2docx-libre:latest --push .
```

## 架构说明

- **转换引擎**：LibreOffice `soffice --headless`
- **并发隔离**：每次请求使用独立的临时目录和 `UserInstallation` 配置，避免锁冲突
- **超时保护**：60 秒转换超时，防止损坏文档导致进程卡死
- **自动清理**：请求结束时递归删除临时文件
- **中文字体**：已内置 `fonts-wqy-zenhei` 和 `fonts-wqy-microhei`，确保中文排版正确
