#!/bin/bash
# Build the optional scientific libraries separately from the app's tools.
set -euo pipefail
dest="${1:-$HOME/Library/Application Support/AstroHunter/science}"
work=$(mktemp -d "${TMPDIR:-/tmp}/astrohunter-science.XXXXXX")
echo "Building in $work"
if [[ -e "$dest" ]]; then
    echo "Choose an empty destination. An environment already exists at $dest." >&2
    exit 1
fi
if [[ $(uname) == Darwin ]]; then
    export LIBOMP_PREFIX="$(brew --prefix libomp)"
    test -f "$LIBOMP_PREFIX/include/omp.h" || { echo "Install libomp first with brew install libomp." >&2; exit 1; }
    cat >"$work/omp-cxx" <<'WRAPPER'
#!/bin/bash
args=()
for arg; do
    if [[ $arg == -fopenmp ]]; then args+=(-Xpreprocessor); fi
    args+=("$arg")
done
exec clang++ -I"$LIBOMP_PREFIX/include" -L"$LIBOMP_PREFIX/lib" "${args[@]}"
WRAPPER
    chmod +x "$work/omp-cxx"
    export CXX="$work/omp-cxx"
fi
uv venv --python 3.11 "$dest"
py="$dest/bin/python"
uv pip install --python "$py" 'leo-vetter==1.2.0' 'triceratops==1.1.0' 'setuptools<81' 'numpy<2' 'pyarrow<19' 'zarr<3'
for spec in heliolinx/heliolinx:3bd11730580043a8bc0b9fead03ef9ef10b34f38 dirac-institute/kbmod:7949ef1eb1df5ef23ad4b4ce2b604cf8334c217f; do
    repo=${spec%:*}
    folder="$work/${repo##*/}"
    git init -q "$folder"
    git -C "$folder" fetch -q --depth 1 "https://github.com/$repo.git" "${spec#*:}"
    git -C "$folder" checkout -q --detach FETCH_HEAD
    git -C "$folder" submodule update --init --depth 1
    uv pip install --python "$py" "$folder" 'numpy<2' 'pyarrow<19' 'zarr<3' 'setuptools<81'
done
uv pip check --python "$py"
"$py" -I -c 'import heliolinx, kbmod.search, leo_vetter.main, triceratops.triceratops'
echo "Science interpreter ready at $py"
