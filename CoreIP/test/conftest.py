import pathlib
import sys

# so `import corefft` finds CoreIP/model
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "model"))
