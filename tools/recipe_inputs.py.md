# Reserved recipe inputs

The fixes packager, combined packager and input importer pass bounded snapshots to the target build’s `nlctl check-recipes`. Its binary stdin starts with two little-endian 32-bit lengths for the document and sidecar. A sidecar length of `0xffffffff` denotes absence. Only successful validation permits the captured bytes to be stored. This helper performs no publication.
