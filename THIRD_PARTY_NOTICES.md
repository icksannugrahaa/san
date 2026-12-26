# Third-Party Notices

SAN (Sandroid Assistant Notch) is an independent rebranded derivative work with
original branding, name, Sandroid mascot, artwork, icons, and synthesized sound
effects owned by Icksan Nugraha (Sandroid).

Portions of the underlying MIT-licensed source code were originally derived from
open-source projects under the MIT License:

---

## Original Upstream Core Source Code (MIT License)

Copyright (c) 2026 Louis Raillé

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

---

## Android Companion & Phone Link Source Code (MIT License)

Copyright (c) 2026 Rhytam Biswas

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

---

## External On-Demand Tools (Not Bundled / Not Linked)

### Mihomo (`MetaCubeX/mihomo`) — GPL-3.0

SAN VPN uses **Mihomo** (`https://github.com/MetaCubeX/mihomo`) strictly as an
external standalone executable downloaded on-demand by the user at runtime into
`~/Library/Application Support/id.my.sandroid.san/vpn/mihomo`. No Mihomo source
code is linked, modified, or bundled into SAN binaries, preserving SAN's MIT
license.

### Warp.yaml (`CMToolbox/Warp.yaml`)

When the user triggers 1-click Cloudflare Worker deployment in SAN VPN, SAN
downloads `_worker.js` on-demand from `https://github.com/CMToolbox/Warp.yaml`
and deploys it directly to the user's own Cloudflare account. It is not bundled
in SAN's source tree or binary.
