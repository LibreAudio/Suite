#!/bin/bash

set -e

montage background-1.png background-2.png -tile 2x1 -geometry +0+0 -background none background.png
montage button-close-1.png button-close-2.png -tile 2x1 -geometry +0+0 -background none button-close.png
montage button-delete-1.png button-delete-2.png -tile 2x1 -geometry +0+0 -background none button-delete.png
montage button-left-1.png button-left-2.png -tile 2x1 -geometry +0+0 -background none button-left.png
montage button-more-1.png button-more-2.png -tile 2x1 -geometry +0+0 -background none button-more.png
montage button-swap-1.png button-swap-2.png -tile 2x1 -geometry +0+0 -background none button-swap.png
montage $(ls param-macro_size-control-*.png | sort) -tile 1x$(ls param-macro_size-control-*.png | wc -l) -geometry +0+0 -background none param-macro_size-control.png
montage $(ls param-deess_amount-control-*.png | sort) -tile 1x$(ls param-deess_amount-control-*.png | wc -l) -geometry +0+0 -background none param-deess_amount-control.png

mv background.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
mv button-close.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
mv button-delete.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
mv button-left.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
mv button-more.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
mv button-swap.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
mv param-macro_size-control.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
mv param-deess_amount-control.png /home/falktx/Source/LibreAudio/Suite/resources/anagram/reverb/artwork/
