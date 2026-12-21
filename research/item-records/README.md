# Item catalogue: fish against a huntable animal

Question: the game's vehicle STORAGE list shows a row for a stowed dead iguana but none for a
stowed fish, although both count toward the storage total. Is the difference in the item catalogue?

Tools (read-only, they change nothing in the game; the image base is per launch, see `vise.log`):

- `mkitempeek.py <base> <hash>...` writes a script that reports which hashes are item keys.
- `mkitemdeep.py <base> <item key>...` writes a script that dumps the rows and what they point at.

Result on 1.0.2.1 (2026-12-20):

- Of every hash in the iguana's and the snook's ped entries (`metapeds.#mt`), exactly one each is
  an item key: the value of field `hash_A6FD0C25`. Iguana `0x36570765`, fish `0x49D27B05`.
  Both are in `items` and `records`, neither in `looks`.
- The two rows and everything behind their pointers match apart from the key itself. So the
  catalogue treats a fish like any carcass, and the missing list row does not come from here.
- The two ped fields that only huntable animals have (`hash_772EC672 = 0x087D1FC0` on 143 models,
  `hash_37D1CEDE = 0x468EA699`) are not item keys, are not in the executable as constants, and are
  not in any file of `data.rpf/data` or `common.rpf` (raw byte search). Where the game reads them
  is unknown.
