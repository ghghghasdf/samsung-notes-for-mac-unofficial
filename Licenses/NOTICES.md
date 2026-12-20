# Third-party components

This is an independent reader. Samsung Notes and Samsung Cloud are names used to identify compatible services. The project has no affiliation with Samsung Electronics.

## Samsung Cloud Notes

The integrated authentication, cloud client, cache, drawing and text decoding modules and the backward-compatible helper are based on [Samsung Cloud Notes](https://github.com/Clascheurduturfu/samsung-cloud-notes), release v1.2.0, commit `ec2dd657cfa12abf8b6b07c941c450cdf2922aba`. The reader statically links selected Swift sources with a reader-specific Keychain adapter. The signed helper is packaged intact with its original notices for accounts connected in earlier versions. A copy of the MIT license is in SamsungCloudNotes-MIT.txt.

## sdocx

The local-file converter runs [twangodev/sdocx](https://github.com/twangodev/sdocx) as a separate command-line program. The stroke reader and pen rendering also refer to that project's format and brush research. The packaged converter is built from the unmodified source at commit `c2acf1e5bdf4e9fc60b84130733538602c4c6e1e`, tagged `sdocx-cli-v1.1.1`. The disk image includes the corresponding source archive, build script and license in its Source directory. See sdocx-GPL-3.0.txt.

To rebuild the converter, unpack sdocx-source.zip, enter the sdocx directory and run `cargo build --release --locked -p sdocx-cli` on an Apple Silicon Mac with Rust 1.92 or later. The build script remaps the home-directory prefix in compiler paths. To rebuild the reader with this executable, set `SDOCX_CLI` to its absolute path before running Scripts/build.sh.
