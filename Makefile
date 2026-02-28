.PHONY: build release run package clean

build:
	./scripts/build.sh

release:
	./scripts/build.sh --release

run: build
	open build/WTW.app

package:
	./scripts/package.sh

clean:
	rm -rf .build build
