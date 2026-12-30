"""Builds and checks the MIT gettext catalogs of the page "Fire, smoke and blood" (fluid/i18n), as glass_i18n.py does the glass's."""
import sys

from glass_i18n import REPO, Addon

# (French words that are the same)
FLUID = Addon('fluid', REPO / 'fluid/addon/lua/nlfluid/i18n_data.lua', 'fluid_i18n.py', 'translations written for this project.',
              {'fr': {'Explosions', 'Ultra'}})


def main(argv=None):
    return FLUID.main(__doc__, argv)


if __name__ == '__main__':
    sys.exit(main())
