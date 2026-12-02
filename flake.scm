;; The goonix flake of slopdrop, beside the Nix flake (flake.nix,
;; default.nix, shell.nix).  The definitions are in guix/slopdrop, the Rust
;; crates in guix/slopdrop/crates.scm (regenerated from Cargo.lock, see
;; there).
;;
;;   guix build .#default     slopdrop with all frontends (IRC, CLI, TUI, web)
;;   guix build .#minimal     slopdrop with the default features (IRC)
;;   guix shell               the development shell
;;
;; goonix has no cargo-watch and no nightly rust-analyzer; rust:tools has
;; the stable rust-analyzer.
(flake
 (format 1)
 (description "slopdrop, a multi-frontend Tcl evaluation bot for IRC")
 (modules "guix")
 (inputs)
 (outputs
  (lambda (in)
    (use-modules (guix packages)
                 (guix gexp)
                 (ice-9 regex)
                 (ice-9 textual-ports)
                 (gnu packages commencement)
                 (gnu packages nss)
                 (gnu packages rust)
                 (gnu packages ssh)
                 (gnu packages tcl)
                 (gnu packages version-control)
                 (slopdrop packages))

    (define version
      (let ((match (string-match "\\[package\\][^[]*\nversion = \"([^\"]+)\""
                                 (call-with-input-file (self-file in "Cargo.toml")
                                   get-string-all))))
        (match:substring match 1)))

    ;; What the build reads: a change elsewhere in the tree rebuilds nothing.
    (define source
      (local-file (source-set in "Cargo.toml" "Cargo.lock" "src" "tcl"
                              "examples" "tests")
                  "slopdrop-source" #:recursive? #t))

    (define slopdrop
      (make-slopdrop source version #:features '("all-frontends")))

    (define slopdrop-minimal
      (make-slopdrop source version #:name "slopdrop-minimal"))

    `((packages
       (default . ,slopdrop)
       (minimal . ,slopdrop-minimal))
      (shells
       (default
        . ,(shell
            (inputs-from (list slopdrop))
            (packages
             (list (list rust "tools")      ;rustfmt, clippy, rust-analyzer
                   (list rust "rust-src")
                   ;; rustc links through cc.  The Nix shell's cc is clang
                   ;; (llvm stdenv); clang is here too, for libclang.
                   gcc-toolchain
                   ;; The Tcl runtime the bot uses, and its git and TLS.
                   tcl tcllib tclcurl git openssh nss-certs
                   (slopdrop-shell-variables))))))))))
