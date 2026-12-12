#!/bin/bash
# These packages use NumPy 2. Keep them apart from the NumPy 1 vetting tools.
set -euo pipefail
dest="${1:-$HOME/Library/Application Support/AstroHunter/analysis}"
if [[ -e "$dest" ]]; then
    echo "Choose a new location. $dest already exists." >&2
    exit 1
fi
uv venv --python 3.12 "$dest"
py="$dest/bin/python"
uv pip install --python "$py" adam-core==0.8.0 pyarrow==26.0.1 requests==2.34.2 photutils==2.3.0 transitleastsquares==2.3.0
uv pip check --python "$py"
"$py" -I -c 'from adam_core.dynamics.propagation import propagate_2body; from photutils.aperture import CircularAperture; from transitleastsquares import transitleastsquares'
echo "Analysis interpreter ready at $py"
