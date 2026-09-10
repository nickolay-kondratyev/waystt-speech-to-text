---
id: nid_vdwo94fxftpqbujnuat3xjys5_e
title: "Dev container missing native build deps for waystt (alsa/clang/cmake)"
status: open
deps: []
links: []
created_iso: 2026-09-10T18:25:18Z
status_updated_iso: 2026-09-10T18:25:18Z
type: chore
priority: 2
assignee: CC_WITH-nickolaykondratyev
tags: [env, build, need-human]
---

The Claude Code podman sandbox for the waystt repo cannot run `./build.sh` (or `./setup_for_fedora.sh build`): the release build fails in `alsa-sys` because `alsa.pc` is absent.

Error:
  The system library `alsa` required by crate `alsa-sys` was not found.

Installing the packages requires sudo with a password, which the agent does not have, so builds cannot be verified inside the container.

Fix: bake the build toolchain into the container image (same set as `setup_for_fedora.sh` DNF_PACKAGES): alsa-lib-devel, pkgconf-pkg-config, clang, cmake, gcc-c++, openssl-devel.

Repo: nickolay-kondratyev_waystt-speech-to-text; see setup_for_fedora.sh phase_deps.

