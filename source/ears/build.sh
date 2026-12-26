set -e
G=/tmp/w/snd/godot-cpp; I="-I$G/include -I$G/gen/include -I$G/gdextension -I$G/gen/include/gdextension"
[ "$1" = linux ] && g++ -std=c++17 -O3 -march=x86-64-v3 -fPIC -shared -DLINUX_ENABLED -DUNIX_ENABLED -DTHREADS_ENABLED -DNDEBUG $I src/ears.cpp $G/bin/libgodot-cpp.linux.template_release.x86_64.a -o libears.so && ls -la libears.so
if [ "$1" = mac ]; then
  mkdir -p mac; Z="python3 -m ziglang c++ -target aarch64-macos.13.0 -std=c++17 -O3 -fvisibility=hidden -fno-exceptions -DMACOS_ENABLED -DUNIX_ENABLED -DTHREADS_ENABLED -DNDEBUG $I"
  find $G/src $G/gen/src -name '*.cpp' | xargs -P2 -I{} sh -c 'o=mac/$(echo {} | md5sum | cut -c1-12).o; [ -f $o ] || '"$Z"' -w -c {} -o $o'
  $Z -c src/ears.cpp -o mac/ears_main.o
  python3 -m ziglang c++ -target aarch64-macos.13.0 -shared -Wl,-install_name,@rpath/libears.dylib mac/*.o -o libears.dylib; ls -la libears.dylib; file libears.dylib
fi
