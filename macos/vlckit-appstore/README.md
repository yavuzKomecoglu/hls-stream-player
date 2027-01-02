# VLCKit of the Mac App Store version

The app on GitHub uses the prebuilt VLCKit 4.0.0a19. That one contains libgcrypt, mbedTLS, libssh2 and the ciphers of FFmpeg. For the App
Store, `macos/scripts/build-vlckit-appstore.sh` builds the same version (VLCKit `5d8547e`, libVLC `85a537d694`) from VideoLAN's source with
[`vlc-system-crypto.patch`](vlc-system-crypto.patch), so that the app has no cryptography besides the system's:

- AES-128 encrypted HLS is decrypted with CommonCrypto instead of libgcrypt. HTTPS already uses the system (Secure Transport).
- Left out: libgcrypt, libssh2 (SFTP), smb2 and libdsm (SMB), NFS, librist (RIST), libarchive and libshout. The app uses none of them.
- FFmpeg's ciphers and VLC's CSA scrambler are replaced by placeholders that report "not available". Files that are encrypted themselves
  (DRM-protected WMV, TS with CSA) do not play.

`macos/scripts/check-crypto.py` searches a binary for the tables of common ciphers; `build-appstore.sh` runs it on every package.

The patch is under the license of the files it changes, LGPL 2.1 or later. *Modified January 2027 by the HLS Stream Player project.*
