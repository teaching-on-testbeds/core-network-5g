# Exploring 5G wireless with OpenAirInterface

Materials for two experiments on a single server, on POWDER or Chameleon:

* [Exploring the 5G core network](https://witestlab.poly.edu/blog/exploring-the-5g-core-network/)
* [Exploring the 5G RAN](https://witestlab.poly.edu/blog/exploring-the-5g-ran/)

`profile.py` is the POWDER profile. `start_chameleon.ipynb` brings up a server on Chameleon.

## Make a new disk image

Both testbeds use a disk image with Ubuntu 24.04, the OpenAirInterface core network v2.2.1, and the OpenAirInterface RAN v2.4.0.

1. Bring up a server:
   * POWDER: instantiate this profile on a `d430`, with the disk image parameter set to `UBUNTU24-64-STD`.
   * Chameleon: launch a `compute_skylake` server with `CC-Ubuntu24.04`. Then run `sudo git clone https://github.com/teaching-on-testbeds/core-network-5g /local/repository`.
2. Run `bash /local/repository/setup/setup.sh`.
3. Run `/local/repository/setup/test.sh`. It runs the steps in both experiments and should print `0 failed`.
4. Save the image as `oai-cn5g-rfsim-v2`, in the POWDER portal or with `cc-snapshot` on Chameleon. Do this at CHI@UC and at CHI@TACC.
