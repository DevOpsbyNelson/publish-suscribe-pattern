import importlib.util
import os
from pathlib import Path

SRC = Path(__file__).resolve().parents[1] / "src"

# boto3 needs a region to build clients at import time; tests never call AWS.
os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")


def load_handler(function_dir, module_name):
    """Import src/<function_dir>/app.py under a unique name (every function has its own app.py)."""
    spec = importlib.util.spec_from_file_location(module_name, SRC / function_dir / "app.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module
