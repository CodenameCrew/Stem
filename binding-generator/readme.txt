first step - get ast:

install python packages:
	pip install cxxheaderparser
	pip install pcpp

https://github.com/robotpy/cxxheaderparser
https://github.com/ned14/pcpp

run python commands (run pcpp from root of library include folder):
	pcpp -o processedHeader.h SDL3/SDL.h
	python -m cxxheaderparser --mode=json processedHeader.h > ast.json

second step - run binding generator:

open cmd at binding generator folder

run in cmd:
	haxe --run Main -i ast.json -o output.hx -lib SDL -removeFunctionPrefix SDL_

-removeFunctionPrefix is an optional thing if you want to auto remove prefixes on haxe side