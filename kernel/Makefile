VERSION := $(shell ls -1 /lib/modules | sort -V | tail -n 1)
DIR = /lib/modules/$(VERSION)/build

obj-m := st7735s.o dongle.o

.PHONY: all clean install check

all: check
	$(MAKE) -C $(DIR) M=$(CURDIR) modules

clean: check
	$(MAKE) -C $(DIR) M=$(CURDIR) clean

install: check
	cp *.ko /lib/modules/$(VERSION)
	depmod -a $(VERSION)
	sh dtb-pro.sh

check:
	@echo "$(VERSION)" | awk -F. '{ exit !(($$1+0 < 7) || ($$1+0 == 7 && $$2+0 < 1)) }' || { echo "ERROR: kernel $(VERSION) is >= 7.1, not supported"; exit 1; }
