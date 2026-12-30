# init.lua (nlglass_optic)

The server's half: checks the text, makes the collision from convex parts, sets weight and sound by the material (`Weigh`) and changes the look (`SetLook`). A stand-in model of glass or
metal, never drawn, tells the engine what bullets hit. From the spawn menu a prism is of heavy flint, a gem a diamond, the others clear glass; it stays where it is put until somebody
takes it. Duplicates keep the text through the networked variable, the engine's own saves through `NLGlassOptic`.
