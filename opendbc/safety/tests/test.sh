#!/usr/bin/env bash
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null && pwd)"
cd $DIR

source ../../../setup.sh

# reset coverage data, including metadata from previous builds
rm -f ./libsafety/*.gcda ./libsafety/*.gcno

# Run each file in its own process, once with UBSan and once with coverage.
# They are separate builds, so UBSan's checks do not count as coverage branches.
# gcov locks the coverage data, so processes can share a build. xargs fails if any of them fails.
build() { python -c "from opendbc.safety.tests.libsafety import libsafety_py; print(libsafety_py._build_libsafety())"; }
UBSAN_LIB="$(SAFETY_COVERAGE=0 build)"
COVERAGE_LIB="$(SAFETY_COVERAGE=1 build)"
trap 'rm -f "$UBSAN_LIB" "$COVERAGE_LIB"' EXIT
for f in test_*.py; do
  echo "0 $UBSAN_LIB $f"
  echo "1 $COVERAGE_LIB $f"
done | xargs -P "$(getconf _NPROCESSORS_ONLN)" -L 1 sh -c \
  'OUT="$(SAFETY_COVERAGE=$0 LIBSAFETY_PATH=$1 python -m unittest "$2" 2>&1)" || { echo "FAILED: $2 (SAFETY_COVERAGE=$0)"; echo "$OUT"; exit 1; }'

# NOTE: we accept that these tools will have slight differences,
# and in return, we get to use the stock toolchain instead of
# installing LLVM on all users' machines
if [ "$(uname)" = "Darwin" ]; then
  GCOV_EXEC="xcrun llvm-cov gcov"
else
  GCOV_EXEC="gcov"
fi

# generate and open report
if [ "$1" == "--report" ]; then
  mkdir -p coverage-out
  gcovr -r ../ --gcov-executable "$GCOV_EXEC" --html-nested coverage-out/index.html
  sensible-browser coverage-out/index.html
fi

# test coverage
GCOV="gcovr -r $DIR/../ --gcov-executable \"$GCOV_EXEC\" -d --fail-under-line=100 --fail-under-branch=100 --txt-metric branch -e ^libsafety"
if ! GCOV_OUTPUT="$(eval $GCOV)"; then
  echo -e "FAILED:\n$GCOV_OUTPUT"
  exit 1
else
  echo "SUCCESS: All checked files have 100% line and branch coverage!"
fi
