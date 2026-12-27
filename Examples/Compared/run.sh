#!/bin/sh
# Measures every page here, each in a process of its own, twice over. The pages made with Lottie, Motion and GSAP load
# those libraries from the network.
set -eu
cd "$(dirname "$0")"
swiftc -O -parse-as-library measure.swift -o measure
for round in 1 2; do
    for page in empty css-only blink-page motion blink-svg gsap lottie \
        bounce-blink bounce-blink-page bounce-lottie bounce-gsap bounce-motion; do
        echo "$page: $(./measure "$PWD/$page.html" "$PWD/../..")"
    done
done
