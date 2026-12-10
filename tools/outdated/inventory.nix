# Every declared package of a host with the layers it could come from, evaluated and never built.
# Design and the output shape: docs/notes/repo/outdated.md
{ flake, host }:

let
  system = "x86_64-linux";
  system_ = flake.nixosConfigurations.${host};
  inherit (system_) config pkgs;
  inherit (pkgs) lib;
  # The pristine stable set: no overlays, so a path that differs from `pkgs` is ours.
  stable = import flake.inputs.nixpkgs {
    inherit system;
    config.allowUnfree = true;
  };

  noCtx = builtins.unsafeDiscardStringContext;
  safe =
    v: d:
    let
      r = builtins.tryEval v;
    in
    if r.success then r.value else d;
  isDrv = p: safe (lib.isDerivation p) false;

  pnameOf = p: safe (p.pname or (lib.getName p)) (lib.getName p);
  versionOf = p: safe (p.version or (lib.getVersion p)) "";

  # The store path is `out`, not `outPath`: toJSON turns any attrset with `outPath` into that string.
  # What one package says about itself; every field is forced under tryEval.
  describe = attr: p: {
    inherit attr;
    out = noCtx (toString p.outPath);
    drvPath = noCtx p.drvPath;
    version = versionOf p;
  };
  # `set.<name>` as a candidate, or null when absent, broken or not a derivation.
  tryAttr =
    label: set: name:
    let
      # deepSeq: describe's fields are lazy, and a broken candidate must fail HERE, not in toJSON.
      r = builtins.tryEval (
        if set ? ${name} && lib.isDerivation set.${name} then
          let
            d = describe "${label}${name}" set.${name};
          in
          builtins.deepSeq d d
        else
          null
      );
    in
    if r.success then r.value else null;

  # The vendored names are derived from the pkgs/ directories: flake/overlays.nix returns a LIST of
  # overlays, so there is no place to export a set. A directory counts when its attribute exists in
  # pkgs and is not the pristine stable one (that also drops pkgs/craft, a builder, and keeps
  # pkgs/openrgb, which is a rev-pinned override, out of the vendored set when it is not a package).
  pkgDirs = builtins.attrNames (
    lib.filterAttrs (_: t: t == "directory") (builtins.readDir (flake.outPath + "/pkgs"))
  );
  differsFromStable =
    n:
    let
      a = outOf pkgs n;
      b = outOf stable n;
    in
    a != null && a != b;
  vendoredNames = builtins.filter (
    n: builtins.pathExists (flake.outPath + "/pkgs/${n}/package.nix") && differsFromStable n
  ) pkgDirs;

  # outPath of `set.<n>`, or null when the attribute is absent or does not evaluate.
  outOf =
    set: n:
    if set ? ${n} && safe (lib.isDerivation set.${n}) false then
      safe (noCtx (toString set.${n}.outPath)) null
    else
      null;

  inputPackages = lib.mapAttrs (_: i: i.packages.${system} or { }) (
    lib.filterAttrs (n: _: n != "self") flake.inputs
  );

  hasRev = p: safe ((p.src.rev or null) != null) false;
  overrideOf =
    n:
    let
      a = outOf pkgs n;
      b = outOf stable n;
    in
    if a != null && b != null && a != b && hasRev pkgs.${n} then tryAttr "pkgs." pkgs n else null;

  candidatesFor =
    n: out:
    lib.filterAttrs (_: v: v != null) {
      vendored = if builtins.elem n vendoredNames then tryAttr "pkgs." pkgs n else null;
      # By name, else an input's `default`, which is what a module takes when the package is named
      # after the project (inputs.quickshell...default is quickshell-wrapped). Matched by store path.
      input =
        let
          byName = lib.mapAttrsToList (i: set: tryAttr "inputs.${i}.packages.${system}." set n) inputPackages;
          byDefault = lib.mapAttrsToList (
            i: set:
            let
              c = tryAttr "inputs.${i}.packages.${system}." set "default";
            in
            if c != null && c.out == out then c else null
          ) inputPackages;
        in
        lib.findFirst (c: c != null) null (byDefault ++ byName);
      override = overrideOf n;
      llmAgents = tryAttr "pkgs.unstable.llm-agents." (pkgs.unstable.llm-agents or { }) n;
      unstable = tryAttr "pkgs.unstable." pkgs.unstable n;
      stable = tryAttr "pkgs." stable n;
    };

  srcHintOf =
    p:
    let
      src = safe (p.src or null) null;
      url = safe (src.url or (builtins.head (src.urls or [ null ]))) null;
      m =
        if url == null then null else builtins.match "https://(github|gitlab)\\.com/([^/]+)/([^/]+)/.*" url;
    in
    if src != null && (safe (src ? owner && src ? repo) false) then
      {
        kind = if safe ((src.domain or "github.com") == "gitlab.com") false then "gitlab" else "github";
        inherit (src) owner repo;
        rev = safe (src.rev or null) null;
      }
    else if m != null then
      {
        kind = builtins.elemAt m 0;
        owner = builtins.elemAt m 1;
        repo = lib.removeSuffix ".git" (builtins.elemAt m 2);
      }
    else if url != null then
      {
        kind = "url";
        url = noCtx url;
      }
    else
      { kind = "none"; };

  fromSystem = map (p: {
    from = "system";
    inherit p;
  }) config.environment.systemPackages;
  fromHome = lib.concatLists (
    lib.mapAttrsToList (
      u: c:
      map (p: {
        from = "home:${u}";
        inherit p;
      }) c.home.packages
    ) (config.home-manager.users or { })
  );

  declared = builtins.filter (e: isDrv e.p) (fromSystem ++ fromHome);
  byOut = builtins.attrValues (
    builtins.listToAttrs (
      map (e: {
        name = noCtx (toString e.p.outPath);
        value = e;
      }) declared
    )
  );

  # A wrapper (a symlinkJoin, or anything exposing `unwrapped`) has no candidate of its own: its
  # direct inputs that ARE a candidate, by store path, say what it wraps (marked via wrapper).
  # A symlinkJoin's `paths` are store-path strings, so the name comes from the path itself.
  wrappedOf =
    p:
    let
      direct = safe ((p.drvAttrs.paths or [ ]) ++ lib.optional (p ? unwrapped) p.unwrapped) [ ];
      pathOf = i: noCtx (toString (i.outPath or i));
      pnameOfPath = s: (builtins.parseDrvName (builtins.substring 33 (-1) (baseNameOf s))).name;
      resolved = map (
        i:
        let
          out = pathOf i;
          pn = if builtins.isAttrs i then pnameOf i else pnameOfPath out;
        in
        {
          pname = pn;
          inherit out;
          candidates = candidatesFor pn out;
          # Where the wrapped package comes from: the wrapper has no src of its own.
          srcHint =
            let
              sets = [
                (pkgs.unstable.llm-agents or { })
                pkgs.unstable
                pkgs
              ];
              hit = lib.findFirst (s: outOf s pn == out) null sets;
            in
            if hit == null then
              { kind = "none"; }
            else
              safe (
                let
                  h = srcHintOf hit.${pn};
                in
                builtins.deepSeq h h
              ) { kind = "none"; };
        }
      ) direct;
    in
    builtins.filter (r: lib.any (c: c.out == r.out) (builtins.attrValues r.candidates)) resolved;

  items = map (
    { from, p }:
    let
      pname = pnameOf p;
      own = candidatesFor pname (noCtx (toString p.outPath));
    in
    {
      name = safe p.name pname;
      inherit pname from;
      version = versionOf p;
      out = noCtx (toString p.outPath);
      drvPath = noCtx p.drvPath;
      srcHint = safe (
        let
          h = srcHintOf p;
        in
        builtins.deepSeq h h
      ) { kind = "none"; };
      candidates = own;
    }
    // (if own == { } then { via = wrappedOf p; } else { })
  ) byOut;

  lock = builtins.fromJSON (builtins.readFile (flake.outPath + "/flake.lock"));
  meta = {
    meta = {
      stdenvs = {
        stable = map (s: noCtx stable.${s}.drvPath) [
          "stdenv"
          "stdenvNoCC"
        ];
        unstable = map (s: noCtx pkgs.unstable.${s}.drvPath) [
          "stdenv"
          "stdenvNoCC"
        ];
      };
      inherit vendoredNames;
      inputs = lib.mapAttrs (_: n: {
        inherit (lock.nodes.${n}) locked original;
      }) (lib.filterAttrs (_: n: builtins.isString n) lock.nodes.root.inputs);
    };
  };
in
[ meta ] ++ items
