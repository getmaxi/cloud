#!/bin/sh

. "$(dirname "$0")/../../modules-install-helper.sh"

# api (python 3.14, uv) and web app. Not here: RAHasher, sigil, rom-converto and the emulators (EmulatorJS, ruffle)
apt-get -y install libmagic1 7zip libpq-dev libmysqlclient-dev
B=/home/ai/build/$MODULE
FILE=romm-${VERSION}.tar.gz
cd /home/ai/build
WGET https://github.com/rommapp/romm/archive/refs/tags/${VERSION}.tar.gz $FILE
rm -rf $B
mkdir $B
tar -xzf $FILE -C $B --strip-components=1 || exit 1
cd $B
cd /home/ai/build
WGET https://github.com/astral-sh/uv/releases/download/0.13.4/uv-aarch64-unknown-linux-gnu.tar.gz uv-0.13.4-aarch64.tar.gz
mkdir -p /home/ai/build/cache/bin
tar -xzf uv-0.13.4-aarch64.tar.gz -C /home/ai/build/cache/bin --strip-components=1
export PATH=/home/ai/build/cache/bin:$PATH UV_CACHE_DIR=/home/ai/build/cache/uv UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=0
# Its .npmrc accepts node 26 only
export npm_config_engine_strict=false
cd $B/frontend
npm ci --no-audit --no-fund || exit 1
npm run build || exit 1
rm -rf node_modules
cd $B/backend/utils/rom_patcher
npm ci --no-audit --no-fund || exit 1
rm -rf $DIR
mkdir -p $DIR
rsync -a --exclude .git $B/ $DIR/
cd $DIR
# The mariadb connector needs libmariadb-dev, in conflict with libmysqlclient-dev: ROMM_DB_DRIVER=mysql or postgresql
uv sync --frozen --no-dev --no-install-package mariadb --python /usr/local/bin/python3.14 || exit 1
[ -f $DIR/frontend/dist/index.html ] || exit 1
# Its image sends the files by nginx (X-Accel-Redirect, mod_zip): here by the api itself
cat >> backend/utils/nginx.py << 'EOF2' || exit 1


# maxi: no nginx in front, same arguments as the two classes above
import base64
import io
import zipfile
from urllib.parse import unquote

from fastapi.responses import FileResponse, StreamingResponse

from config import CACHE_BASE_PATH, LIBRARY_BASE_PATH


def _local_path(path: str) -> str:
    for prefix, base in (("/library/", LIBRARY_BASE_PATH), ("/cache/", CACHE_BASE_PATH)):
        if path.startswith(prefix) and ".." not in PurePath(path).parts:
            return f"{base}/{path[len(prefix):]}"
    raise ValueError(f"unexpected download path {path!r}")


class _Buffer(io.RawIOBase):
    """Unseekable output of zipfile, emptied after each block."""

    def __init__(self) -> None:
        self.data = bytearray()

    def writable(self) -> bool:
        return True

    def write(self, block: Any) -> int:
        self.data += block
        return len(block)

    def take(self) -> bytes:
        data = bytes(self.data)
        self.data.clear()
        return data


def _zip_blocks(lines: list[ZipContentLine]) -> Any:
    out = _Buffer()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_STORED, allowZip64=True) as archive:
        for line in lines:
            if line.encoded_location.startswith("/decode?value="):
                archive.writestr(line.filename, base64.b64decode(unquote(line.encoded_location[14:])))
                yield out.take()
                continue
            with (
                open(_local_path(unquote(line.encoded_location)), "rb") as source,
                archive.open(zipfile.ZipInfo(line.filename), "w", force_zip64=True) as target,
            ):
                while block := source.read(1 << 20):
                    target.write(block)
                    yield out.take()
    yield out.take()


class ZipResponse(StreamingResponse):  # type: ignore[no-redef]
    def __init__(self, *, content_lines: Collection[ZipContentLine], filename: str, **kwargs: Any):
        kwargs.setdefault("headers", {})["Content-Disposition"] = content_disposition(filename)
        super().__init__(_zip_blocks(list(content_lines)), media_type="application/zip", **kwargs)


class FileRedirectResponse(FileResponse):  # type: ignore[no-redef]
    def __init__(
        self,
        *,
        download_path: Path | PurePath,
        filename: str | None = None,
        disposition: str = "attachment",
        **kwargs: Any,
    ):
        media_type = kwargs.pop("media_type", "application/octet-stream")
        kwargs.setdefault("headers", {})["Content-Disposition"] = content_disposition(filename or download_path.name, disposition)
        super().__init__(_local_path(str(download_path)), media_type=media_type, **kwargs)
EOF2
.venv/bin/python -m py_compile backend/utils/nginx.py || exit 1
# Pictures and fonts beside the built web app; the covers are in the data of the module
cp -a frontend/assets/. frontend/dist/assets/
mkdir -p frontend/dist/assets/romm
ln -sfn /disk/admin/modules/romm/resources frontend/dist/assets/romm/resources
ln -sfn node_modules/rom-patcher/rom-patcher-js backend/utils/rom_patcher/rom-patcher-js
