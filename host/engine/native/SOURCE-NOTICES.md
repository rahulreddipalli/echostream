# EchoStream Host Engine source notices

EchoStream Host Engine includes code derived from Apollo v0.4.6 at [revision 0cd32ab](https://github.com/ClassicOldSong/Apollo/tree/0cd32abaaa141d262477d039ac447b38fe99c394), itself derived from [Sunshine](https://github.com/LizardByte/Sunshine). The engine source distribution includes the upstream [license](LICENSE) and [notices](NOTICE).

EchoStream modified this source to provide its managed Windows engine, local catalog and pairing controls, game startup and window monitoring, and stream lifecycle integration.

The `third-party` directory contains the dependency source and its original notices.

| Dependency | Source revision |
| --- | --- |
| libdisplaydevice | `a0674741ec9a5eea335cddc0e7002b9f50782909` |
| nanors | `19f07b513e924e471cadd141943c1ec4adc8d0e0` |
| nv-codec-headers | `22441b505d9d9afc1e3002290820909846c24bdc` |
| nvapi-open-source-sdk | `cce4e90b629f712ae6eebafac97739bd1196cdef` |
| Simple-Web-Server | `5b29c7004cc53252a8eff06d62899c8847ada971` |
| ViGEmClient | `8d71f6740ffff4671cdadbca255ce528e3cd3fef` |
| moonlight-common-c | `ad329b240f18826f320ce6a99226b36354b86b59` |
| ENet | `115a10baa1d7f291ff5b870765610fd3b4a6e43c` |

The Windows FFmpeg build inputs come from [build-deps at revision cf5dffa](https://github.com/LizardByte/build-deps/tree/cf5dffaf4c62a5e5e2949c37b642cfc5ad962b98).
