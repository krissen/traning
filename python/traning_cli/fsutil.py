"""Small file-system helpers shared by the writers of data files."""

import os
import threading
from pathlib import Path


def atomic_write(path: Path, data: str | bytes) -> None:
    """Replace *path* with *data* so that no reader ever sees half a file.

    The temporary file ends in ``.tmp``, which keeps it out of the
    ``*.json`` globs and matches the data repo's ignore rule.
    """
    tmp = path.with_name(f"{path.name}.{os.getpid()}.{threading.get_ident()}.tmp")
    try:
        if isinstance(data, bytes):
            tmp.write_bytes(data)
        else:
            tmp.write_text(data, encoding="utf-8")
        os.replace(tmp, path)
    finally:
        tmp.unlink(missing_ok=True)
