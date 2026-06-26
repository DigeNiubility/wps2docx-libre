#!/bin/bash
# =============================================================================
# WPS 转 DOCX 转换服务 - 一键测试脚本
# 注意事项：该脚本会使用 100 MB 左右的磁盘空间用于 Docker 镜像缓存。
# =============================================================================
set -euo pipefail

cd "$(dirname "$0")"

echo "=========================================="
echo "  WPS → DOCX 转换服务 测试脚本"
echo "=========================================="

# ---- 1. 构建 ----
echo ""
echo "[1/6] 构建 Docker 镜像..."
docker compose build

# ---- 2. 启动 ----
echo ""
echo "[2/6] 启动容器..."
docker compose up -d

# ---- 3. 等待服务就绪 ----
echo ""
echo "[3/6] 等待服务就绪..."
for i in $(seq 1 30); do
    if docker compose exec wps2docx curl -sf http://localhost:8000/health > /dev/null 2>&1; then
        echo "      服务已就绪（第 ${i}s）"
        break
    fi
    if [ "$i" -eq 30 ]; then
        echo "      错误：服务启动超时"
        docker compose logs
        exit 1
    fi
    sleep 1
done

# ---- 4. 获取宿主机映射端口 ----
echo ""
echo "[4/6] 获取宿主机映射端口..."
for i in $(seq 1 10); do
    PORT_INFO=$(docker compose port wps2docx 8000 2>/dev/null || true)
    if [ -n "$PORT_INFO" ]; then
        HOST_PORT=$(echo "$PORT_INFO" | cut -d: -f2)
        echo "      宿主机端口: $HOST_PORT"
        break
    fi
    sleep 1
done

# ---- 5. 生成测试 WPS 文件 ----
echo ""
echo "[5/6] 生成测试 WPS 文件..."
# 在容器内创建文本 → 用 LibreOffice 转为 .doc → 复制出来重命名为 .wps
docker compose exec wps2docx sh -c '
    echo "WPS 转换测试 - 中文内容测试 您好世界！你好，LibreOffice！" > /tmp/test.txt
    soffice --headless --convert-to doc --outdir /tmp /tmp/test.txt 2>/dev/null
' || {
    echo "      容器内转换失败，尝试备用方案..."
    # 备选：直接用 Python 生成一个最小 .doc 文件
    docker compose exec wps2docx python3 -c "
import struct, os
doc_data = bytes.fromhex(
    'd0cf11e0a1b11ae10000000000000000'
    '00000000000000003e000300feff0900'
    '06000000000000000000000000000000'
).ljust(512, b'\x00')
doc_data += b'\xff\xfe' + 'WPS 转换测试 - 中文内容测试 您好世界！\\r\\n'.encode('utf-16-le')
with open('/tmp/test.doc', 'wb') as f:
    f.write(doc_data)
"
}
# 复制出容器
docker compose cp wps2docx:/tmp/test.doc ./test.wps 2>/dev/null

if [ ! -f test.wps ] || [ "$(stat -c%s test.wps 2>/dev/null || stat -f%z test.wps 2>/dev/null)" -lt 10 ]; then
    echo "      错误：生成测试文件失败"
    exit 1
fi
echo "      测试文件: test.wps ($(stat -c%s test.wps 2>/dev/null || stat -f%z test.wps 2>/dev/null) bytes)"

# ---- 6. 调用转换接口 ----
echo ""
echo "[6/6] 调用转换接口..."
echo ""
HTTP_CODE=$(curl -s -o output.docx -w "%{http_code}" \
    -X POST \
    -F "file=@test.wps" \
    "http://localhost:${HOST_PORT:-8000}/convert")

if [ "$HTTP_CODE" = "200" ]; then
    FILE_SIZE=$(stat -c%s output.docx 2>/dev/null || stat -f%z output.docx 2>/dev/null)
    echo "      HTTP $HTTP_CODE - 转换成功！"
    echo "      输出文件: output.docx ($FILE_SIZE bytes)"
    echo ""
    echo "=========================================="
    echo "  ✅ 测试通过！"
    echo "=========================================="
    echo ""
    echo "后续可以使用其他 .wps 文件测试："
    echo "  curl -X POST -F \"file=@your-file.wps\" \\"
    echo "    http://localhost:${HOST_PORT:-8000}/convert -o result.docx"
else
    echo "      HTTP $HTTP_CODE"
    cat output.docx 2>/dev/null || true
    echo ""
    echo "  ❌ 测试失败"
    exit 1
fi
