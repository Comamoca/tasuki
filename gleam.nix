{
  lib,
  newScope,
  beamPackages,
  buildGleam,
  fetchgit,
}:

let
  inherit (beamPackages) buildMix buildRebar3 fetchHex;
in

lib.makeScope newScope (self: {
  exception = buildGleam {
    name = "exception";
    version = "2.1.1";
    otpApplication = "exception";

    src = fetchHex {
      pkg = "exception";
      version = "2.1.1";
      sha256 = "sha256-a96pUkgJNZk5HDtd8YNcXGqGw1PC+ZzlObRQ40Mv4Rc=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };

  gleam_crypto = buildGleam {
    name = "gleam_crypto";
    version = "1.6.0";
    otpApplication = "gleam_crypto";

    src = fetchHex {
      pkg = "gleam_crypto";
      version = "1.6.0";
      sha256 = "sha256-Lenk71PPb+4EnU92VzH3F496Ea764A7uY791NrNUrT8=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };

  gleam_erlang = buildGleam {
    name = "gleam_erlang";
    version = "1.3.0";
    otpApplication = "gleam_erlang";

    src = fetchHex {
      pkg = "gleam_erlang";
      version = "1.3.0";
      sha256 = "sha256-ESStOqIRQ+WvD8XPPZUp9tuMoD5DpVcRtgtrezh0N1w=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };

  gleam_http = buildGleam {
    name = "gleam_http";
    version = "4.5.0";
    otpApplication = "gleam_http";

    src = fetchHex {
      pkg = "gleam_http";
      version = "4.5.0";
      sha256 = "sha256-ONflaYdZ1E8hQ282Uln3AVEE9vr6Ixgc0LK7Dltnvis=";
    };

    beamDeps = with self; [
      gleam_stdlib
      splitter
    ];
  };

  gleam_javascript = buildGleam {
    name = "gleam_javascript";
    version = "1.0.1";
    otpApplication = "gleam_javascript";

    src = fetchHex {
      pkg = "gleam_javascript";
      version = "1.0.1";
      sha256 = "sha256-1ULEtPQOlC9dM3LVJEGfpSGnu5LWIa9pbMKG6J2ILVU=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };

  gleam_json = buildGleam {
    name = "gleam_json";
    version = "3.1.0";
    otpApplication = "gleam_json";

    src = fetchHex {
      pkg = "gleam_json";
      version = "3.1.0";
      sha256 = "sha256-RP2qiEe+j8SMp6HAiXBr1UutzExFsjepku3fnyzbKDY=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };

  gleam_otp = buildGleam {
    name = "gleam_otp";
    version = "1.3.0";
    otpApplication = "gleam_otp";

    src = fetchHex {
      pkg = "gleam_otp";
      version = "1.3.0";
      sha256 = "sha256-3kymhQhC8CZu6VMXol3WoKDyDN+rfArcLmMlHXw8cuw=";
    };

    beamDeps = with self; [
      gleam_erlang
      gleam_stdlib
    ];
  };

  gleam_stdlib = buildGleam {
    name = "gleam_stdlib";
    version = "1.3.2";
    otpApplication = "gleam_stdlib";

    src = fetchHex {
      pkg = "gleam_stdlib";
      version = "1.3.2";
      sha256 = "sha256-BEQsHMrPqxA0nVzE/KDOa+8jI0cxSZvi4k/d/Q+d+vM=";
    };
  };

  gleeunit = buildGleam {
    name = "gleeunit";
    version = "1.11.0";
    otpApplication = "gleeunit";

    src = fetchHex {
      pkg = "gleeunit";
      version = "1.11.0";
      sha256 = "sha256-7DGrp0JWrqUx7fgWmTHXdbuzhP7QqKG9xN2TVOPiGCY=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };

  glisten = buildGleam {
    name = "glisten";
    version = "9.0.1";
    otpApplication = "glisten";

    src = fetchHex {
      pkg = "glisten";
      version = "9.0.1";
      sha256 = "sha256-d5WqUIMGVvOgMWprJllfiTyDJy2pAbNAXjEznKoxoQs=";
    };

    beamDeps = with self; [
      gleam_erlang
      gleam_otp
      gleam_stdlib
      logging
    ];
  };

  gramps = buildGleam {
    name = "gramps";
    version = "6.0.1";
    otpApplication = "gramps";

    src = fetchHex {
      pkg = "gramps";
      version = "6.0.1";
      sha256 = "sha256-1VY2By3uFz9lhqVnnTwC7HoN4/hka3jDUbcpCP8iPfc=";
    };

    beamDeps = with self; [
      gleam_crypto
      gleam_erlang
      gleam_http
      gleam_stdlib
    ];
  };

  hinoto = buildGleam {
    name = "hinoto";
    version = "0.0.1";
    otpApplication = "hinoto";

    src = fetchgit {
      url = "https://github.com/Comamoca/hinoto";
      rev = "cb713cf5565fdcf805f1b94ba286cfe173e0bfb2";
      hash = "sha256-paxfZHioyd3tGqibGJv9QObnwAWNzXDsCFIMJgGu5gY=";
    };

    beamDeps = with self; [
      gleam_erlang
      gleam_http
      gleam_javascript
      gleam_stdlib
      mist
    ];
  };

  hpack_erl = buildRebar3 {
    name = "hpack_erl";
    version = "0.3.0";
    otpApplication = "hpack";

    src = fetchHex {
      pkg = "hpack_erl";
      version = "0.3.0";
      sha256 = "sha256-1hN9cHkWnYxIXGli3+Jhr1ue9g+8VXNEURweZePZX7A=";
    };
  };

  logging = buildGleam {
    name = "logging";
    version = "1.5.0";
    otpApplication = "logging";

    src = fetchHex {
      pkg = "logging";
      version = "1.5.0";
      sha256 = "sha256-vF8Yzl3ZaGEAIp/lQJvcPdXEbVp98vgErS2PDdbFBg4=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };

  mist = buildGleam {
    name = "mist";
    version = "6.0.3";
    otpApplication = "mist";

    src = fetchHex {
      pkg = "mist";
      version = "6.0.3";
      sha256 = "sha256-GwfzIdX6DLFi2BSW8t6WrrbviYD084IwpMw/hJSX4CA=";
    };

    beamDeps = with self; [
      exception
      gleam_erlang
      gleam_http
      gleam_otp
      gleam_stdlib
      glisten
      gramps
      hpack_erl
      logging
    ];
  };

  splitter = buildGleam {
    name = "splitter";
    version = "1.3.0";
    otpApplication = "splitter";

    src = fetchHex {
      pkg = "splitter";
      version = "1.3.0";
      sha256 = "sha256-jxSFMG4NWRaKOeEu2IRPn2FuxZw8Y6/P2uBNvWhpDLw=";
    };

    beamDeps = with self; [
      gleam_stdlib
    ];
  };
})
