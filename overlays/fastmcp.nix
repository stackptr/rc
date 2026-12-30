# One fastmcp test expects client data without the `issuer` field that mcp
# 1.30 adds, so the build fails; the library is fine. mcp-nixos needs it.
# Drop once nixpkgs has fastmcp 3.4.18, which skips the test too
# (nixpkgs#609134).
final: prev: {
  pythonPackagesExtensions =
    prev.pythonPackagesExtensions
    ++ [
      (pyFinal: pyPrev: {
        fastmcp = pyPrev.fastmcp.overridePythonAttrs (old: {
          disabledTests = old.disabledTests ++ ["test_storage_data_structure"];
        });
      })
    ];
}
