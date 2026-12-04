#!/bin/zsh
# Double-click to build Jax Configurator. The .deb lands in packages/ next to this file.
cd "$(dirname "$0")" && bash ./build-on-mac.sh
