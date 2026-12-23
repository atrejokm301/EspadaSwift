#!/bin/zsh
# The engine that runs ZONOS3-Mini on the processor: Zyphra's C++ (MIT) and ggml (MIT), built here
# from two fixed commits together with Zonos/zonos_voice.cpp. The result is too big for git.
# Nothing is built again until a commit, the wrapper or this script changes.
set -euo pipefail
here=${0:A:h}
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
zonos=77a3bafdeb2eb2b99d1c15d2bf3339b6062bfc74   # github.com/Zyphra/ZONOS3-Mini
ggml=a05c9922613c6a2230dbb1d0de679519ecafb4f0    # github.com/ggml-org/ggml, the one that commit asks for
# Every iPhone since the 12 and every iPad with an M chip.
march=${ZONOS_MARCH:-armv8.4-a+dotprod+fp16}
mark="$march $(cat $0 $here/Zonos/* | shasum -a 256 | cut -d' ' -f1)"
[[ -f $here/Runtime/version && $(<$here/Runtime/version) == $mark && -d $here/Runtime/zonos.xcframework ]] && exit 0

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
# A commit's name is the fingerprint of all it holds: git takes nothing else for it.
get() { # folder, address, commit, what is needed of it
  git init -q "$1"
  git -C "$1" sparse-checkout set --no-cone ${=4}
  git -C "$1" fetch -q --depth 1 --filter=blob:none "$2" "$3"
  git -C "$1" -c advice.detachedHead=false checkout -q FETCH_HEAD
  [[ $(git -C "$1" rev-parse HEAD) == $3 ]]
}
get "$tmp/z" https://github.com/Zyphra/ZONOS3-Mini $zonos "/servers/ggml/src/ /servers/ggml/vendor/ /servers/ggml/patches/ /model/src/zonos3/registries/" &
one=$!
get "$tmp/g" https://github.com/ggml-org/ggml $ggml "/src/ /include/ !/src/ggml-*/ /src/ggml-cpu/ /src/ggml-blas/" & two=$!
wait $one; wait $two

s=$tmp/z/servers/ggml g=$tmp/g gen=$tmp/gen; mkdir -p "$gen"
print '#define GGML_VERSION "0"\n#define GGML_COMMIT "'$ggml'"' > "$gen/ggml-version.h"
# Zyphra's own changes to ggml, as far as they touch the parts used here.
for patch in $s/patches/*.patch; do
  git -C $g apply --exclude='tests/*' --exclude='src/ggml-'{metal,cuda,sycl}'/*' $patch
done
for name in languages generation; do # what their CMake does: the settings, inside the program
  { print "#pragma once\n#include <cstddef>\nstatic const unsigned char zonos3_${name}_json[] = {"
    xxd -i < "$tmp/z/model/src/zonos3/registries/$name.json"
    print "};\nstatic const size_t zonos3_${name}_json_len = sizeof(zonos3_${name}_json);"
  } > "$gen/zonos3-$name-json.h"
done

files=($g/src/{ggml.c,ggml.cpp,ggml-alloc.c,ggml-backend.cpp,ggml-backend-meta.cpp,ggml-opt.cpp,ggml-threading.cpp,ggml-quants.c,gguf.cpp,ggml-backend-dl.cpp,ggml-backend-reg.cpp}
  $g/src/ggml-cpu/{ggml-cpu.c,ggml-cpu.cpp,repack.cpp,hbm.cpp,quants.c,traits.cpp,binary-ops.cpp,unary-ops.cpp,vec.cpp,ops.cpp,arch/arm/quants.c,arch/arm/repack.cpp}
  $g/src/ggml-cpu/tiled/{tiled,tiled-kernel}.cpp
  $g/src/ggml-blas/ggml-blas.cpp
  $s/src/{zonos3,zonos3-graph,zonos3-sampler,zonos3-prompt,zonos3-tokenizer,zonos3-steer,zonos3-languages,zonos3-generation,zonos3-accent,zonos3-text,zac}.cpp
  $here/Zonos/zonos_voice.cpp)
flags=(-O3 -DNDEBUG -march=$march -fvisibility=hidden -w -D_DARWIN_C_SOURCE -DGGML_SCHED_MAX_COPIES=4
  -DGGML_USE_CPU -DGGML_USE_BLAS -DGGML_USE_CPU_REPACK -DGGML_USE_ACCELERATE -DGGML_BLAS_USE_ACCELERATE
  -DACCELERATE_NEW_LAPACK -DACCELERATE_LAPACK_ILP64
  -I$gen -I$g/include -I$g/src -I$g/src/ggml-cpu -I$s/src -I$s/vendor -I$here/Zonos)

build() { # name, sdk, target
  local o=$tmp/$1 sdk=$(xcrun --sdk $2 --show-sdk-path) f; mkdir -p $o
  for f in $files; do
    print -rn -- "$f"; print -n '\0'
  done | xargs -0 -P 8 -I{} zsh -c '
    f=$1 o=$2; shift 2
    [[ $f == *.c ]] && x=(clang -std=gnu11) || x=(clang++ -std=gnu++17)
    xcrun $x "$@" -c "$f" -o "$o/$(print -rn -- $f | shasum | cut -c1-10).o" || exit 255' _ {} $o $flags -isysroot $sdk -target $3
  xcrun libtool -static -no_warning_for_no_symbols -o $o/libzonos.a $o/*.o
}
build ios iphoneos arm64-apple-ios18.0
build sim iphonesimulator arm64-apple-ios18.0-simulator
if [[ -n ${ZONOS_MAC:-} ]]; then build mac macosx arm64-apple-macos15.0; cp $tmp/mac/libzonos.a "$ZONOS_MAC"; fi

mkdir -p $tmp/h/ZonosVoice; cp $here/Zonos/zonos_voice.h $tmp/h/ZonosVoice/
print 'module ZonosVoice { header "zonos_voice.h" link "c++" link framework "Accelerate" export * }' > $tmp/h/ZonosVoice/module.modulemap
xcrun xcodebuild -create-xcframework -library $tmp/ios/libzonos.a -headers $tmp/h -library $tmp/sim/libzonos.a -headers $tmp/h \
  -output $tmp/zonos.xcframework > /dev/null
mkdir -p "$here/Runtime"
# Only what this script made is ever replaced.
for old in zonos onnxruntime; do [[ -d $here/Runtime/$old.xcframework ]] && mv "$here/Runtime/$old.xcframework" "$tmp/old-$old"; done
mv $tmp/zonos.xcframework "$here/Runtime/"
print -r -- $mark > "$here/Runtime/version"
