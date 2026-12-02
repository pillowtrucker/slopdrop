;;; The goonix packages of slopdrop, used by ../../flake.scm.  The source is
;;; the flake's own tree, so make-slopdrop takes it as an argument.

(define-module (slopdrop packages)
  #:use-module (guix packages)
  #:use-module (guix gexp)
  #:use-module (guix git-download)
  #:use-module (guix utils)
  #:use-module (guix search-paths)
  #:use-module (guix build-system cargo)
  #:use-module (guix build-system gnu)
  #:use-module (guix build-system trivial)
  #:use-module ((guix licenses) #:prefix license:)
  #:use-module (gnu packages compression)
  #:use-module (gnu packages curl)
  #:use-module (gnu packages llvm)
  #:use-module (gnu packages pkg-config)
  #:use-module (gnu packages ssh)
  #:use-module (gnu packages tcl)
  #:use-module (gnu packages tls)
  #:use-module (gnu packages version-control)
  #:export (tclcurl
            tcltk-source
            make-slopdrop
            slopdrop-shell-variables))

;; TclCurl, Tcl's binding of libcurl (the httpx ensemble of slopdrop uses
;; it), as nixpkgs builds it: a TEA extension, configured against Tcl.
(define tclcurl
  (package
    (name "tclcurl")
    (version "7.22.1")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://github.com/flightaware/tclcurl-fa")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "1i1h3fryhml8aclzcxnhbn6h640qdi68alj0fbvnbg5a53wqy2sx"))))
    (build-system gnu-build-system)
    (arguments
     (list
      #:tests? #f                       ;the tests fetch from the network
      #:configure-flags
      #~(list (string-append "--with-tcl=" #$tcl "/lib")
              (string-append "--with-tclinclude=" #$tcl "/include")
              ;; Or TEA installs into Tcl's own lib directory.
              (string-append "--exec-prefix=" #$output)
              "--enable-stubs")))
    (inputs (list curl tcl))
    (home-page "https://github.com/flightaware/tclcurl-fa")
    (synopsis "Tcl interface to libcurl")
    (description
     "TclCurl gives Tcl programs the libcurl library, to fetch and send files
over the protocols libcurl knows.")
    (license license:tcl/tk)))

;; The git dependency of Cargo.lock: the tcltk workspace at the pinned
;; commit.  Its crates tcl and tcl_derive are vendored by hand (see
;; vendor-tcltk below), because cargo cannot read a workspace as one
;; vendored crate.
(define tcltk-source
  (origin
    (method git-fetch)
    (uri (git-reference
          (url "https://github.com/oooutlk/tcltk")
          (commit "6a47ce0e120091f4dd72b89d38fd72808cdc81b3")))
    (file-name (git-file-name "rust-tcltk" "0.1.9.6a47ce0"))
    (sha256
     (base32 "1315dvw1w8f2n4r5ynlplmbvfag2jci2gyqa7nc26hsy1wf1yfbq"))))

(define (tcllib-directory)
  (string-append "lib/tcllib" (package-version tcllib)))

(define* (make-slopdrop source version
                        #:key (name "slopdrop") (features '()))
  "Return slopdrop built from SOURCE with the cargo FEATURES."
  (package
    (name name)
    (version version)
    (source source)
    (build-system cargo-build-system)
    (arguments
     (list
      #:install-source? #f
      #:features `',features
      ;; tests/web_frontend_tests.rs does not compile (the Nix flake skips
      ;; them for the same reason).
      #:tests? #f
      #:phases
      #~(modify-phases %standard-phases
          (add-after 'unpack-rust-crates 'vendor-tcltk
            (lambda* (#:key (vendor-dir "guix-vendor") #:allow-other-keys)
              ;; The crates tcl and tcl_derive of the tcltk workspace, as
              ;; directory crates beside the others; tcl's path dependency
              ;; on ../tcl_derive is resolved by version instead.
              (copy-recursively #$(file-append tcltk-source "/tcl")
                                (string-append vendor-dir "/rust-tcl-0.1.9"))
              (copy-recursively #$(file-append tcltk-source "/tcl_derive")
                                (string-append vendor-dir
                                               "/rust-tcl-derive-0.1.5"))
              (for-each make-file-writable
                        (find-files vendor-dir "^Cargo\\.toml$"))
              (substitute* (string-append vendor-dir
                                          "/rust-tcl-0.1.9/Cargo.toml")
                (("path = \"\\.\\./tcl_derive\", ") ""))
              (substitute* "Cargo.toml"
                (("^tcl = \\{ git = \"https://github.com/oooutlk/tcltk\", \
package = \"tcl\" \\}")
                 "tcl = \"0.1.9\""))
              (unless (string-contains
                       (call-with-input-file "Cargo.toml"
                         (@ (ice-9 textual-ports) get-string-all))
                       "tcl = \"0.1.9\"")
                (error "Cargo.toml has no tcltk git dependency to replace"))))
          (add-after 'install 'wrap
            (lambda _
              (wrap-program (string-append #$output "/bin/slopdrop")
                `("TCL_LIBRARY" =
                  (,(string-append #$tcl "/lib/tcl"
                                   #$(version-major+minor
                                      (package-version tcl)))))
                `("TCLLIBPATH" " " =
                  (,(string-append #$tclcurl "/lib")
                   ,(string-append #$tcllib "/" #$(tcllib-directory))))
                `("PATH" ":" prefix
                  (,(string-append #$git "/bin")
                   ,(string-append #$openssh "/bin")))))))))
    ;; libclang 21, as in the Nix flake: with goonix's default clang (22),
    ;; bindgen 0.64 (the one clib uses for the tcl crate) makes Tcl_Obj an
    ;; opaque type, and the tcl crate does not compile (E0609).
    (native-inputs (list clang-21 pkg-config))
    (inputs (cons* openssl zlib tcl
                   (cargo-inputs 'slopdrop #:module '(slopdrop crates))))
    (home-page "https://github.com/pillowtrucker/slopdrop")
    (synopsis "Multi-frontend Tcl evaluation bot for IRC")
    (description
     "slopdrop evaluates Tcl for IRC channels and other frontends, keeping
its state in a git repository.")
    (license license:agpl3)))

(define (slopdrop-shell-variables)
  "Return a package that has nothing but search paths: the variables of the
Nix development shell that goonix does not set by itself, relative to the
profile, so that `guix shell' and `guix shell --search-paths' both set them."
  (package
    (name "slopdrop-shell-variables")
    (version "0")
    (source #f)
    (build-system trivial-build-system)
    (arguments (list #:builder #~(mkdir #$output)))
    (native-search-paths
     (list
      ;; bindgen (through the tcl crate's clib) loads libclang.
      (search-path-specification
       (variable "LIBCLANG_PATH")
       (separator #f)
       (files '("lib")))
      ;; Tcl puts the parent of its library, the profile's lib, on its
      ;; auto_path, where TclCurl is.
      (search-path-specification
       (variable "TCL_LIBRARY")
       (separator #f)
       (files (list (string-append
                     "lib/tcl" (version-major+minor (package-version tcl))))))))
    (home-page "https://github.com/pillowtrucker/slopdrop")
    (synopsis "Variables of the slopdrop development shell")
    (description "This package sets the variables of the slopdrop development
shell through its search paths.")
    (license license:agpl3)))
