import logging
import os
import subprocess
import tempfile
import uuid
from pathlib import Path

from fastapi import FastAPI, File, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse, JSONResponse
from starlette.background import BackgroundTask

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger("wps2docx")

app = FastAPI(
    title="WPS to DOCX Converter",
    description="基于 LibreOffice 的 WPS 转 DOCX 无头转换服务",
    version="1.0.0",
)

MAX_FILE_SIZE = 100 * 1024 * 1024
CONVERSION_TIMEOUT = 60


@app.exception_handler(Exception)
async def global_exception_handler(request: Request, exc: Exception):
    logger.exception("Unhandled exception")
    return JSONResponse(
        status_code=500,
        content={"detail": f"服务器内部错误：{str(exc)}"},
    )


@app.get("/health")
async def health():
    return {"status": "ok"}


def _run_libreoffice(cmd: list[str], tmp_root: Path, input_path: Path) -> str | None:
    """运行 LibreOffice 转换，返回输出文件路径，失败返回 None"""
    lo_user = str(tmp_root / f"lo-{uuid.uuid4().hex[:8]}")
    full_cmd = [
        "soffice",
        "--headless",
        "--norestore",
        f"-env:UserInstallation=file://{lo_user}",
        "--convert-to",
        "docx",
        "--outdir",
        str(tmp_root),
        str(input_path),
    ]
    logger.info("Running: %s", " ".join(full_cmd))

    result = subprocess.run(
        full_cmd,
        capture_output=True,
        text=True,
        timeout=CONVERSION_TIMEOUT,
    )
    logger.info("LibreOffice stdout: %s", result.stdout)
    logger.info("LibreOffice stderr: %s", result.stderr)

    if result.returncode != 0:
        logger.warning("LibreOffice return code: %d", result.returncode)
        return None

    # 推断输出文件名：LibreOffice 会替换扩展名为 .docx
    output_path = tmp_root / f"{input_path.stem}.docx"
    if output_path.exists():
        return str(output_path)
    return None


@app.post("/convert")
async def convert_wps_to_docx(file: UploadFile = File(...)):
    if not file.filename or not file.filename.lower().endswith(".wps"):
        raise HTTPException(status_code=422, detail="仅支持 .wps 格式文件")

    contents = await file.read()
    if len(contents) > MAX_FILE_SIZE:
        raise HTTPException(
            status_code=413,
            detail=f"文件超过大小限制（{MAX_FILE_SIZE // (1024 * 1024)} MB）",
        )

    tmp_root = Path(tempfile.gettempdir()) / f"wps2docx-{uuid.uuid4().hex}"
    tmp_root.mkdir(parents=True, exist_ok=True)

    stem = Path(file.filename).stem
    output_path: str | None = None

    try:
        # 方案 A：按 .doc 转换（.wps 本质是 Word 97 二进制格式）
        input_doc = tmp_root / f"{stem}.doc"
        input_doc.write_bytes(contents)
        output_path = _run_libreoffice(
            ["--convert-to", "docx"],
            tmp_root,
            input_doc,
        )

        # 方案 B：按原始 .wps 扩展名转换
        if not output_path:
            logger.warning("Plan A failed, trying Plan B (.wps extension)...")
            input_wps = tmp_root / file.filename
            input_wps.write_bytes(contents)
            output_path = _run_libreoffice(
                ["--convert-to", "docx"],
                tmp_root,
                input_wps,
            )

        if not output_path:
            raise HTTPException(
                status_code=422,
                detail="LibreOffice 转换失败，未能生成输出文件。请检查源文件是否损坏。",
            )

        # 验证输出文件是否有效
        magic = Path(output_path).read_bytes()[:4]
        if magic != b"PK\x03\x04":
            raise HTTPException(
                status_code=422,
                detail=f"输出文件格式无效（magic={magic.hex()}）",
            )

        # 使用 BackgroundTask 在文件发送完毕后清理临时目录
        def cleanup():
            import shutil
            shutil.rmtree(tmp_root, ignore_errors=True)

        logger.info("Conversion successful: %s", output_path)
        return FileResponse(
            path=output_path,
            media_type="application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            filename=f"{stem}.docx",
            background=BackgroundTask(cleanup),
        )

    except subprocess.TimeoutExpired:
        raise HTTPException(status_code=408, detail=f"转换超时（{CONVERSION_TIMEOUT} 秒）")

    except HTTPException:
        # HTTPException 直接透传，同时清理临时文件
        import shutil
        shutil.rmtree(tmp_root, ignore_errors=True)
        raise
