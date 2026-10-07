import pathlib
import sys

# Puts the driver directory on the import path, so `import an5165` works wherever pytest runs.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
