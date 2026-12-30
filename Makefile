all: clean out.bin list diff

out.bin:
	cp -f elink.asm out.asm
	as6500 -l -p -w -o out.asm
	rm -f out.asm
	aslink -i out
	srec_cat out.hex -intel -offset -0xF000 -o out.bin -binary
	rm -f out.hlr out.hex out.rel

list: out.bin
	cat out.lst

diff: out.bin
	echo "17710ca33e4c663cf4939fe08979a7c43e3874ba" > original.sha1
	openssl sha1 out.bin | cut -d ' ' -f 2 > out.sha1
	diff original.sha1 out.sha1

clean:
	rm -f out.* original.sha1
