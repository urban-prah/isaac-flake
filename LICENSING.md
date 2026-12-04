# Package licensing and redistribution

This is a packaging audit, not legal advice. License metadata is a conservative
classification, not permission to redistribute. Check the terms of every
component and any agreement applicable to the recipient.

## Isaac Sim 6.2.0

The [6.2.0 source license](https://github.com/isaac-sim/IsaacSim/blob/v6.2.0/LICENSE)
licenses the repository software under Apache-2.0. It identifies Kit, models,
and textures as additional components with separate terms. This package downloads
the standalone x86-64 ZIP, not the source repository. The ZIP contains a root
`LICENSE.txt` headed NVIDIA Omniverse License Agreement and separately licensed
components. That file points to the latest agreement. It does not by itself
resolve which agreement governs each component of this archive.

The source license links the [Isaac Sim Additional Software and Materials
License](https://www.nvidia.com/en-us/agreements/enterprise-software/isaac-sim-additional-software-and-materials-license/),
last modified June 9, 2025. Sections 1 and 2 grant installation and use on NVIDIA
GPUs and restrict distribution and modification. Section 3 describes internal
access by authorized users. Its scope and relationship to the agreement bundled
in this exact ZIP need NVIDIA's confirmation. The
[6.2.0 redistributable components page](https://docs.isaacsim.omniverse.nvidia.com/6.2.0/common/redistributable-ov-software.html)
lists specific components and use cases. It does not establish a grant for this
whole archive.

Until clarified, the ZIP and packaged output are classified as unfree and not
redistributable, alongside the Apache classification. Do not publish either
in a binary cache. The build patches NVIDIA files and ELF interpreters. Ask NVIDIA
whether those changes are permitted under the terms governing the ZIP.

## Isaac Lab

The pinned [Isaac Lab README](https://github.com/isaac-sim/IsaacLab/blob/968fb369b72b5b17d1d1fc7ad17c834d2bc23ef0/README.md#license)
identifies BSD-3-Clause for the framework and Apache-2.0 for Mimic. It states
that assets not explicitly listed in `docs/licenses` fall under the Isaac Sim
license. This flake copies the complete source tree, including Mimic and assets,
and the output references Isaac Sim. The aggregate and copied-source output are
therefore conservatively marked BSD-3-Clause, Apache-2.0, and unfree. This does
not change the BSD license of the framework itself. Review individual assets
before redistributing the source archive or an assembled output.

## MCP server

The pinned [kit-usd-agents license](https://github.com/NVIDIA-Omniverse/kit-usd-agents/blob/4ce780d659078e7e7c12448778d3b05c842e6ffb/LICENSE)
and the MCP package's classifier identify Apache-2.0. The independent MCP
server does not bundle Isaac Sim. Its Apache metadata remains unchanged. The
MCP data files and the Python environment's third-party licenses still require
separate review before redistributing their complete closure.

## Streaming client 2.0.0

The client has its own license, reproduced in `resources/LICENSE` in the
packaged client and in NVIDIA's [6.2.0 documentation](https://docs.isaacsim.omniverse.nvidia.com/6.2.0/common/license-isaac-sim-webrtc-streaming-client.html).
Section 1 permits binary distribution incorporated into an application only
under stated conditions, including material additional functionality and access
only through that application. Section 2 restricts other distribution and
modification. These terms do not establish that a standalone Nix package can be
publicly cached or patched. Keep its unfree classification and ask NVIDIA.

## Nix cache policy

`lib.licenses.unfree` is conservative: in the pinned nixpkgs, its `free` and
`redistributable` fields are false. `unfreeRedistributable` would assert a grant
not established here. For comparison, nixpkgs uses that classification for the
NVIDIA Cg toolkit and a redistributable CUDA EULA for CUDA runtime packages,
but marks cuDNN's EULA non-redistributable. Their terms do not grant rights to
Isaac Sim or the streaming client.

`hydraPlatforms = []` excludes the marked packages from Hydra's normal job
selection. Metadata is not a cache access control: fetchers, flake inputs,
intermediate store paths, other Hydra jobs, and third-party caches can still
copy outputs. Cache operators must independently exclude the affected paths and
closures. Do not assume a private cache is permitted for recipients outside the
license's authorized-user scope.

Ask NVIDIA which agreement and component terms apply to the exact 6.2.0 ZIP,
whether source and patched Nix outputs can be shared in public or restricted
binary caches, which Isaac Lab assets are covered, and whether the client
package's patching and redistribution are permitted. Resolve those questions
before changing these classifications to redistributable or upstreaming them.
