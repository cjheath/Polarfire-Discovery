import pathlib
import sys

# Put CoreIP/model on the import path so `import corefft` finds it.
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "model"))
