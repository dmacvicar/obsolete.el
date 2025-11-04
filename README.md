# obsolete.el

`obsolete.el` is a tiny helper library that spots obsolete bits of your Emacs config. Right now it scans customized variables and themes that point at removed settings, then hands you either a plain pretty-printed report or an interactive table that links back to where the value was set.

The idea would be to extend it with more tools to keep your configuration up to date with the current way of doing things.

![screenshot](img/screenshot.png)

## Motivation

I was playing with the [mu4e](https://www.djcbsoftware.nl/code/mu/mu4e.html) setting `mu4e-html2text-command` to revisit whether [shr](https://www.gnu.org/software/emacs/manual/html_node/eww/index.html) or piping via [w3m](https://w3m.sourceforge.net/) produced better results. I did not see any difference, and it took me a long time to realize the variable is obsolete and now the message view is [based on gnu and uses shr by default](https://www.djcbsoftware.nl/code/mu/mu4e/MSGV-Rich_002dtext-and-images.html).

So I thought, how can I know which variables I customize are obsolete?

## Quick start

1. **Built-in VC install (Emacs 29+)**
   Drop this in your config and restart; `package-vc` takes care of cloning, autoloads, and byte-compilation.

   ```elisp
   (use-package obsolete
     :vc (:fetcher github :repo "dmacvicar/obsolete.el"))
   ```

2. **Elpaca recipe**

   ```elisp
   (use-package obsolete
     :ensure (obsolete
              :repo "dmacvicar/obsolete.el"
              :host github))
   ```

3. Run `M-x obsolete-report-customized-variables` to pop up a buffer with the current findings, or `M-x obsolete-report-customized-variables-table` for a sortable tabular view. Prefer raw data? Call `(obsolete-list-customized-variables)` instead.

The table view shows the replacement (when one exists), when the variable was marked obsolete, the upstream message, and the first match of the variable in your config. Hit `RET` on a row—or click the `Location` cell—to jump straight to that spot. Obsolescence info comes from the variables’ `byte-obsolete-variable` property, so make sure the packages that mark them obsolete are loaded before running the report.

If you keep customizations in additional files, add them via `M-x customize-option RET obsolete-extra-search-files` so the locator knows where to look.

## Author

* Duncan Mac-Vicar P. <duncan@mac-vicar.eu>

## License

* GPLv3
