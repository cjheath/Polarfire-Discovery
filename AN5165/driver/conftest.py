import pathlib
import sys

# so `import an5165` works when pytest runs from anywhere
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
