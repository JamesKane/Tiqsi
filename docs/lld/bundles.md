<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Bundles

Status: built

`CFBundle` and `NSBundle` ([storage §4](../designs/storage.md)). Written, not adapted. In `Sources/CoreFoundation/`: `TqBundle.m` (the record, layouts,
resources), `TqLanguages.c`, `TqImages.c` (loaded code and the formats of executables), `CFBundle.m`, `CFPlugIn.c`; `Sources/Foundation/NSBundle.m`.

## 1. The record

**One record for each folder,** in a table by the folder's real path, under one lock. It has the path as it was first given, the layout, the
dictionary of `Info.plist`, the strings tables that were read, and the handle of its code. `CFBundle` and `NSBundle` are objects of their own that point to it.

- The record knows each of its two objects weakly. Asking for a bundle again gives the same object while it lives.
- The record goes when both objects have gone, unless its code was loaded. So a bundle that was replaced on the disk is read anew.
- On a Mac `bundleWithURL:` can give another object than `bundleWithPath:`. Here it is always one.

## 2. Layouts

| | Found by | `Info.plist` | Resources | Executable |
|---|---|---|---|---|
| New | `Contents/` | `Contents/` | `Contents/Resources/` | `Contents/MacOS/`; natively `Contents/FreeBSD/` |
| Framework, old | `Resources/` | `Resources/` | `Resources/` | The folder itself |
| Flat | Neither | The folder | The folder | The folder itself |

Any folder is a bundle, with an empty dictionary if it has no `Info.plist`. The executable is `CFBundleExecutable`, or the folder's name without
its extension. There is none if the file is missing.

**The main bundle** is the folder whose layout holds the process's executable: `X.app` for `X.app/Contents/MacOS/x`, else the folder that the executable is
in. Its dictionary may stand in the executable, in the section `__TEXT,__info_plist` of a Mach-O file.

`CFBundleNumericVersion` is added to the dictionary: `1.2.3b4` is two digits, one, one, the stage (20 development, 40 alpha, 60 beta, 80 final) and the build. A
version of another form is 0.

## 3. Languages

`TqLanguagesMatch` takes the languages that exist and those that are preferred. **The first preferred language that exists in any form decides,** and the
result is that language's forms, from the closest one:

1. The same region
2. The region that stands for a group: `419` for Latin America, `001` and then `GB` for English outside North America, `PT` for Portuguese outside Brazil, `HK` for Macau
3. No region, or else the region that the language is assumed to have (`en-US`, `pt-BR`, `zh-Hans-CN`)
4. If there was none of these, the first form in any region

- A script must be the same. One that is not written follows from the region, for Chinese (`zh-TW` is `Hant`), or is the usual one of the language.
- Old names are understood: `English`, `iw`, `no`. Results are spelled as they were given.
- With no match, the result is English if it exists, and else the first.

The preferred languages are `AppleLanguages` of the program's preferences; without it, `LC_ALL`, `LC_MESSAGES` or `LANG`; without them English. A bundle takes its development
region before English.

## 4. Resources

- A lookup asks for the file in the resources folder first, then in the folders `<language>.lproj` of the bundle's languages, then in `Base.lproj`.
- With a language given, only that one is asked after the folder itself, by its exact name.
- **Nothing is remembered but strings tables.** Each lookup asks the system, and on a Mac compares the case of the name, since the disk does not.
- A name without an extension finds nothing if there is only a file with one. No name but an extension finds the first such file by name.

A string is looked up in the first `<table>.strings` that these folders have, and in no other. A key that is missing gives the value, or the key if that is empty.
In each folder `<table>.stringsdict` goes first: a text there is the answer, a dictionary is a format whose words follow a number
([format-strings §10](format-strings.md)), and anything else raises.

## 5. Code

- The executable is loaded with `dlopen`, and its names are kept from other libraries. After the load the notice has the names of the classes that
  the image defines, found by `dladdr` on each class.
- `unload` closes the handle only if the image defines no class. Neither runtime can forget one.
- **`bundleForClass:`** takes the image that defines the class or, for one made while running, its superclass; finds the folder by §2's layouts read backwards;
  and gives the main bundle if that folder does not have this executable. A class of the CoreFoundation library gives Foundation's bundle.
- `preflight` reads the header of the file: the architectures of a Mach-O or ELF file.
- Errors: 4 if there is no executable, 3585 for another architecture, 3587 for others, with the loader's text.

## 6. Plug-ins

`CFPlugIn` is a `CFBundle` whose dictionary has `CFPlugInFactories`. The factories are in one table by UUID. A factory's instances keep the plug-in loaded:
`CFPlugInAddInstanceForFactory` and `CFPlugInRemoveInstanceForFactory` count them.

## 7. Tests

`Tests/bundles`: bundles that the test writes, with languages by table, resources, strings; and `Tests/Fixtures/plugin`, built as a bundle, that is loaded.

## 8. Open items

1. `.loctable` files, which a Mac's own frameworks have, are not read.
2. Names with a device (`~ipad`) or a scale (`@2x`) are ordinary names.
