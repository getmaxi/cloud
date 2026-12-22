/* Linux kernel driver for st7735s
 *
 * Copyright (C) 2019 by Always Innovating, Inc.
 * Author: Gregoire Gentil <gregoire@gentil.com>
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public License as
 * published by the Free Software Foundation; either version 2 of
 * the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 59 Temple Place, Suite 330, Boston,
 * MA 02111-1307 USA
 *
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/delay.h>
#include <linux/spi/spi.h>
#include <linux/gpio.h>
#include <linux/gpio/driver.h>
#include <linux/of_gpio.h>
#include <linux/fs.h>
#include <linux/poll.h>
#include <linux/cdev.h>
#include <linux/mutex.h>
#include <linux/vmalloc.h>
#include <linux/version.h>

#define WIDTH 128
#define HEIGHT 128
#define DEPTH 3
#define SCREENBUFFERSIZE (WIDTH * HEIGHT * DEPTH)
#define VS10x3_MAJOR 200

struct st7735sPriv {
	struct spi_device *spi;
	struct class *cls;
	struct device *dev;
	struct cdev cdev;
	struct work_struct work;
	struct spi_transfer spi_transfer;
	struct spi_message spi_message;
	struct mutex lock; // serializes SPI and the shared spi_message/spiTx
	unsigned char spiTx[WIDTH * HEIGHT * 2];
	int debug;
	int backlight;
	int wd;
	int at;
	int nrst;
	int rotation;
	unsigned char *framebuffer;
	size_t framebuffersize;
};

static DECLARE_WAIT_QUEUE_HEAD(st7735s_wait);

//Functions
// spi_write_then_read copies into a DMA-safe buffer: no stack buffer handed to spi_sync
static void screenCommand(struct st7735sPriv *priv, unsigned char cmd) {
	gpio_set_value(priv->wd, 0);
	spi_write_then_read(priv->spi, &cmd, 1, NULL, 0);
	gpio_set_value(priv->wd, 1);
}

static void screenData(struct st7735sPriv *priv, unsigned char data) {
	spi_write_then_read(priv->spi, &data, 1, NULL, 0);
}

static void init_(struct st7735sPriv *priv) {
	printk("Dongle-ST7735S: screenInit\n");

	screenCommand(priv, 0x11); //Sleep out
	screenCommand(priv, 0x11); //Sleep out
	msleep(50);
	screenCommand(priv, 0xB1);
	screenData(priv, 0x01);
	screenData(priv, 0x2c);
	screenData(priv, 0x2d);
	screenCommand(priv, 0xB2);
	screenData(priv, 0x02);
	screenData(priv, 0x35);
	screenData(priv, 0x36);
	screenCommand(priv, 0xB3);
	screenData(priv, 0x01);
	screenData(priv, 0x2c);
	screenData(priv, 0x2d);
	screenData(priv, 0x01);
	screenData(priv, 0x2c);
	screenData(priv, 0x2d);
	screenCommand(priv, 0xB4); //Dot inversion
	screenData(priv, 0x03);
	screenCommand(priv, 0xC0);
	screenData(priv, 0xa2);
	screenData(priv, 0x02);
	screenData(priv, 0x84);
	screenCommand(priv, 0xC1);
	screenData(priv, 0XC5);
	screenCommand(priv, 0xC2);
	screenData(priv, 0x0a);
	screenData(priv, 0x00);
	screenCommand(priv, 0xC3);
	screenData(priv, 0x8a);
	screenData(priv, 0x2A);
	screenCommand(priv, 0xC4);
	screenData(priv, 0x8a);
	screenData(priv, 0xEE);
	screenCommand(priv, 0xC5); //VCOM
	screenData(priv, 0x0e);
	screenCommand(priv, 0x36); //MX, MY, RGB mode
	screenData(priv, 0xc8); //0xa8 \BA\E1\C6\C1
	screenCommand(priv, 0xE0);
	screenData(priv, 0x0f);
	screenData(priv, 0x1a);
	screenData(priv, 0x0f);
	screenData(priv, 0x18);
	screenData(priv, 0x2f);
	screenData(priv, 0x28);
	screenData(priv, 0x20);
	screenData(priv, 0x22);
	screenData(priv, 0x1f);
	screenData(priv, 0x1b);
	screenData(priv, 0x23);
	screenData(priv, 0x37);
	screenData(priv, 0x00);
	screenData(priv, 0x07);
	screenData(priv, 0x02);
	screenData(priv, 0x10);
	screenCommand(priv, 0xE1);
	screenData(priv, 0x0f);
	screenData(priv, 0x1b);
	screenData(priv, 0x0f);
	screenData(priv, 0x17);
	screenData(priv, 0x33);
	screenData(priv, 0x2c);
	screenData(priv, 0x29);
	screenData(priv, 0x2e);
	screenData(priv, 0x30);
	screenData(priv, 0x39);
	screenData(priv, 0x3f);
	screenData(priv, 0x3B);
	screenData(priv, 0x00);
	screenData(priv, 0x01);
	screenData(priv, 0x04);
	screenData(priv, 0x13);
	screenCommand(priv, 0x3A); //65k mode
	screenData(priv, 0x05);

	screenCommand(priv, 0x29); //Display on
}

static void screenArea_(struct st7735sPriv *priv, int xs, int xe, int ys, int ye) {
	screenCommand(priv, 0x2B);
	screenData(priv, 0);
	screenData(priv, xs);
	screenData(priv, 0);
	screenData(priv, xe);

	screenCommand(priv, 0x2A);
	screenData(priv, 0);
	screenData(priv, ys);
	screenData(priv, 0);
	screenData(priv, ye);

	screenCommand(priv, 0x2C);
}

static void updateTx(struct st7735sPriv *priv, uint8_t x, uint8_t y, uint8_t w, uint8_t h) {
	screenArea_(priv, 32 + y, 32 + y + h - 1, x, x + w - 1);
	memset(&priv->spi_message, 0, sizeof(struct spi_message));
	memset(&priv->spi_transfer, 0, sizeof(struct spi_transfer));
	priv->spi_transfer.tx_buf = priv->spiTx;
	priv->spi_transfer.len = 2 * h * w;
	spi_message_init(&priv->spi_message);
	spi_message_add_tail(&priv->spi_transfer, &priv->spi_message);
	spi_sync(priv->spi, &priv->spi_message);
}

static unsigned int convert24to16(unsigned char r, unsigned char g, unsigned char b) {
	return ((r >> 3) << 11) | ((g >> 2) << 5) | ((b >> 3) << 0);
}

static void update(struct st7735sPriv *priv, uint8_t x, uint8_t y, uint8_t w, uint8_t h) {
	int xx, yy;
	for (yy = 0; yy < h; yy++)
		for (xx = 0; xx < w; xx++) {
			int posFb = DEPTH * (yy * w + xx);
			int posTx;
			if (priv->rotation == 0)
				posTx = (yy * w + xx) * 2;
			else if (priv->rotation == 1)
				posTx = ((w - 1 - xx) * h + yy) * 2;
			else if (priv->rotation == 2)
				posTx = ((h - 1 - yy) * w + w - 1 - xx) * 2;
			else
				posTx = (xx * h + h - 1 - yy) * 2;
			unsigned int c = convert24to16(priv->framebuffer[posFb + 2], priv->framebuffer[posFb + 1], priv->framebuffer[posFb + 0]);
			priv->spiTx[posTx] = c >> 8;
			priv->spiTx[posTx + 1] = c & 0xFF;
		}
	if (priv->rotation == 0)
		updateTx(priv, x, y, w, h);
	else if (priv->rotation == 1)
		updateTx(priv, y, WIDTH - w - x, h, w);
	else if (priv->rotation == 2)
		updateTx(priv, WIDTH - w - x, HEIGHT - h - y, w, h);
	else if (priv->rotation == 3)
		updateTx(priv, HEIGHT - h - y, x, h, w);
}

static void rect(struct st7735sPriv *priv, uint8_t x, uint8_t y, uint8_t w, uint8_t h, uint16_t color) {
	int xx, yy;
	for (yy = 0; yy < h; yy++)
		for (xx = 0; xx < w; xx++) {
			priv->spiTx[2 * yy * w + 2 * xx] = color >> 8;
			priv->spiTx[2 * yy * w + 2 * xx + 1] = color & 0xFF;
		}
	updateTx(priv, x, y, w, h);
}

#include "screenWait.h"

static void reset_(struct st7735sPriv *priv) {
	gpio_set_value(priv->nrst, 0);
	msleep(50);
	gpio_set_value(priv->nrst, 1);
}

static void startup_(struct st7735sPriv *priv) {
	reset_(priv);
	init_(priv);
	memcpy(priv->framebuffer, screenWait, SCREENBUFFERSIZE);
	update(priv, 0, 0, WIDTH, HEIGHT);
}

// Area inside the screen: keeps w * h within framebuffer and spiTx
static int areaOk(int x, int y, int w, int h) {
	return x >= 0 && y >= 0 && w > 0 && h > 0 && x + w <= WIDTH && y + h <= HEIGHT;
}

static ssize_t write_init(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	mutex_lock(&priv->lock);
	init_(priv);
	mutex_unlock(&priv->lock);
	return count;
}

static DEVICE_ATTR(init, 0220, NULL, write_init);

static ssize_t write_reset(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	mutex_lock(&priv->lock);
	reset_(priv);
	mutex_unlock(&priv->lock);
	return count;
}

static DEVICE_ATTR(reset, 0220, NULL, write_reset);

static ssize_t write_rect(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	int x, y, w, h, color;
	if (sscanf(buf, "%d %d %d %d %d", &x, &y, &w, &h, &color) != 5 || !areaOk(x, y, w, h))
		return -EINVAL;
	mutex_lock(&priv->lock);
	rect(priv, x, y, w, h, color);
	mutex_unlock(&priv->lock);
	return count;
}

static DEVICE_ATTR(rect, 0220, NULL, write_rect);

static ssize_t write_update(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	int x, y, w, h;
	if (sscanf(buf, "%d %d %d %d", &x, &y, &w, &h) != 4 || !areaOk(x, y, w, h))
		return -EINVAL;
	mutex_lock(&priv->lock);
	update(priv, x, y, w, h);
	mutex_unlock(&priv->lock);
	return count;
}

static DEVICE_ATTR(update, 0220, NULL, write_update);

///////////////////////////////////////////

static int st7735s_open(struct inode *inode, struct file *filp) {
	struct st7735sPriv *priv = container_of(inode->i_cdev, struct st7735sPriv, cdev);
	filp->private_data = priv;
	if (priv->debug >= 1)
		printk("Dongle-ST7735S: open\n");
	return 0;
}

// Always from the start of the framebuffer (f_pos ignored), at most SCREENBUFFERSIZE bytes
static ssize_t st7735s_read(struct file *filp, char __user *buf, size_t count, loff_t *f_pos) {
	struct st7735sPriv *priv = (struct st7735sPriv *)filp->private_data;
	count = min_t(size_t, count, SCREENBUFFERSIZE);
	if (priv->debug >= 1)
		printk("Dongle-ST7735S: read %zu\n", count);
	if (copy_to_user(buf, priv->framebuffer, count))
		return -EFAULT;
	return count;
}

static ssize_t st7735s_write(struct file *filp, const char __user *buf, size_t count, loff_t *f_pos) {
	struct st7735sPriv *priv = (struct st7735sPriv *)filp->private_data;
	count = min_t(size_t, count, SCREENBUFFERSIZE);
	if (priv->debug >= 1)
		printk("Dongle-ST7735S: write %zu\n", count);
	if (copy_from_user(priv->framebuffer, buf, count))
		return -EFAULT;
	return count;
}

// vmalloc_user pages are refcounted by the mapping: they outlive rmmod while still mapped
static int st7735s_mmap(struct file *filp, struct vm_area_struct *vma) {
	struct st7735sPriv *priv = (struct st7735sPriv *)filp->private_data;
	if (remap_vmalloc_range(vma, priv->framebuffer, vma->vm_pgoff) < 0) {
		printk("Dongle-ST7735S: remap_vmalloc_range failed\n");
		return -EINVAL;
	}
	return 0;
}

static int st7735s_release(struct inode *inode, struct file *filp) {
	struct st7735sPriv *priv = (struct st7735sPriv *)filp->private_data;
	if (priv->debug >= 1)
	printk("Dongle-ST7735S: release\n");
	return 0;
}

static struct file_operations st7735s_fops = {
	.owner = THIS_MODULE,
	.open = st7735s_open,
	.read = st7735s_read,
	.write = st7735s_write,
	.mmap = st7735s_mmap,
	.release = st7735s_release,
};

static ssize_t show_debug(struct device *dev, struct device_attribute *attr, char *buf) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	return sprintf(buf, "%u\n", priv->debug);
}

static ssize_t write_debug(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	unsigned long i;

		if (kstrtoul(buf, 10, &i))
		return -EINVAL;

	priv->debug = i;
	return count;
}

static DEVICE_ATTR(debug, 0660, show_debug, write_debug);

static ssize_t show_rotation(struct device *dev, struct device_attribute *attr, char *buf) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	return sprintf(buf, "%u\n", priv->rotation);
}

static ssize_t write_rotation(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	unsigned long i;

		if (kstrtoul(buf, 10, &i))
		return -EINVAL;

	if (i > 3)
		return -EINVAL;
	priv->rotation = i;
	return count;
}

static DEVICE_ATTR(rotation, 0660, show_rotation, write_rotation);

static ssize_t show_backlight(struct device *dev, struct device_attribute *attr, char *buf) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	return sprintf(buf, "%u\n", gpio_get_value(priv->backlight));
}

static ssize_t write_backlight(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	unsigned long i;
		if (kstrtoul(buf, 10, &i))
		return -EINVAL;

	gpio_set_value(priv->backlight, i);
	return count;
}

static DEVICE_ATTR(backlight, 0660, show_backlight, write_backlight);

static ssize_t show_wd(struct device *dev, struct device_attribute *attr, char *buf) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	return sprintf(buf, "%u\n", gpio_get_value(priv->wd));
}

static ssize_t write_wd(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	unsigned long i;
		if (kstrtoul(buf, 10, &i))
		return -EINVAL;

	gpio_set_value(priv->wd, i);
	return count;
}

static DEVICE_ATTR(wd, 0660, show_wd, write_wd);

static ssize_t show_at(struct device *dev, struct device_attribute *attr, char *buf) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	return sprintf(buf, "%u\n", gpio_get_value(priv->at));
}

static ssize_t write_at(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	unsigned long i;
		if (kstrtoul(buf, 10, &i))
		return -EINVAL;

	gpio_set_value(priv->at, i);
	return count;
}

static DEVICE_ATTR(at, 0660, show_at, write_at);

#define hex2Int(a) (a >= '0' && a <= '9' ? (a - '0') : ( a - 'a' + 10))
static ssize_t write_spi(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	int len = strlen(buf) / 2;
	int i;
	mutex_lock(&priv->lock);
	for (i = 0; i < len; i++)
		priv->spiTx[i] = hex2Int(buf[2 * i]) * 16 + hex2Int(buf[2 * i + 1]);
	memset(&priv->spi_message, 0, sizeof(struct spi_message));
	memset(&priv->spi_transfer, 0, sizeof(struct spi_transfer));
	priv->spi_transfer.tx_buf = priv->spiTx;
	priv->spi_transfer.len = len;
	spi_message_init(&priv->spi_message);
	spi_message_add_tail(&priv->spi_transfer, &priv->spi_message);
	spi_sync(priv->spi, &priv->spi_message);
	mutex_unlock(&priv->lock);
	return count;
}

static DEVICE_ATTR(spi, 0220, NULL, write_spi);

static ssize_t show_rst(struct device *dev, struct device_attribute *attr, char *buf) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	return sprintf(buf, "%u\n", !gpio_get_value(priv->nrst));
}

static ssize_t write_rst(struct device *dev, struct device_attribute *attr, const char *buf, size_t count) {
	struct st7735sPriv *priv = dev_get_drvdata(dev);
	unsigned long i;
		if (kstrtoul(buf, 10, &i))
		return -EINVAL;

	gpio_set_value(priv->nrst, !i);
	return count;
}

static DEVICE_ATTR(rst, 0660, show_rst, write_rst);

static struct attribute *st7735s_attributes[] = {
	&dev_attr_reset.attr,
	&dev_attr_init.attr,
	&dev_attr_rect.attr,
	&dev_attr_update.attr,
	&dev_attr_debug.attr,
	&dev_attr_rotation.attr,
	&dev_attr_backlight.attr,
	&dev_attr_wd.attr,
	&dev_attr_at.attr,
	&dev_attr_spi.attr,
	&dev_attr_rst.attr,
	NULL,
};

static struct attribute_group st7735s_attr_group = {
	.attrs = st7735s_attributes,
};

static char *my_class_devnode(const struct device *dev, umode_t *mode) {
	if (mode)
		*mode = 0666;
	return NULL;
}

// "gpios" phandle list when given (ARTIK), else the overlay's Pi pin + RP1 chip base (569 or 571 depending on the kernel)
static int screenPin(struct device *dev, int index, const char *name, const char *label, int *gpio) {
	struct gpio_device *gdev;
	u32 pin;
	int ret;

	*gpio = of_get_named_gpio(dev->of_node, "gpios", index);
	if (*gpio == -ENOENT || *gpio == -EINVAL) {
		if (of_property_read_u32(dev->of_node, name, &pin))
			return -EINVAL;
		gdev = gpio_device_find_by_label("pinctrl-rp1");
		if (!gdev)
			return -EPROBE_DEFER;
		*gpio = gpio_device_get_base(gdev) + pin;
		gpio_device_put(gdev);
	}
	if (*gpio < 0)
		return *gpio;
	ret = devm_gpio_request_one(dev, *gpio, GPIOF_OUT_INIT_HIGH, label);
	if (ret < 0)
		printk("Dongle-ST7735S: Failed to request GPIO %d for %s\n", *gpio, label);
	return ret;
}

static void st7735sChown(struct device *dev) {
	static const char *const names[] = { "backlight", "rotation", "reset", "init", "rect", "update" };
	kuid_t uid = make_kuid(&init_user_ns, 0);
	kgid_t gid = make_kgid(&init_user_ns, 100);
	int i;
	for (i = 0; i < ARRAY_SIZE(names); i++)
		if (sysfs_file_change_owner(&dev->kobj, names[i], uid, gid))
			printk("Dongle-ST7735S: Failed to chown %s\n", names[i]);
}

static int st7735s_probe(struct spi_device *spi) {
	struct st7735sPriv *priv;
	struct device *dev = &spi->dev;
	int error;

	printk("Dongle-ST7735S: Enter probe\n");
	spi->bits_per_word = 8;
	spi->mode = SPI_MODE_3;
	error = spi_setup(spi);
	printk("Dongle-ST7735S: spi_setup:%d\n", error);
	priv = devm_kzalloc(dev, sizeof(*priv), GFP_KERNEL);
	if (!priv)
		return -ENOMEM;
	mutex_init(&priv->lock);
	priv->spi = spi;
	priv->framebuffersize = PAGE_ALIGN(SCREENBUFFERSIZE);
	priv->framebuffer = vmalloc_user(priv->framebuffersize);
	if (!priv->framebuffer)
		return -ENOMEM;
	spi_set_drvdata(spi, priv);

	error = screenPin(dev, 0, "bcklit", "BACKLIGHT", &priv->backlight);
	if (!error)
		error = screenPin(dev, 1, "wd", "WD", &priv->wd);
	if (!error)
		error = screenPin(dev, 2, "nrst", "NRST", &priv->nrst);
	if (!error)
		error = screenPin(dev, 3, "at", "AT", &priv->at);
	if (error)
		goto errFb;

	// Screen ready before the device and sysfs files are visible
	startup_(priv);

	error = register_chrdev_region(MKDEV(VS10x3_MAJOR, 0), 1, "dongle_screen_f");
	if (error)
		goto errFb;
	cdev_init(&priv->cdev, &st7735s_fops);
	priv->cdev.owner = THIS_MODULE;
	error = cdev_add(&priv->cdev, MKDEV(VS10x3_MAJOR, 0), 1);
	if (error)
		goto errRegion;
	priv->cls = class_create("st7735s");
	if (IS_ERR(priv->cls)) {
		error = PTR_ERR(priv->cls);
		goto errCdev;
	}
	priv->cls->devnode = my_class_devnode;
	priv->dev = device_create(priv->cls, NULL, MKDEV(VS10x3_MAJOR, 0), NULL, "dongle_screen_f");
	if (IS_ERR(priv->dev)) {
		error = PTR_ERR(priv->dev);
		goto errClass;
	}
	error = sysfs_create_group(&dev->kobj, &st7735s_attr_group);
	if (error)
		goto errDevice;
	st7735sChown(dev);

	printk("Dongle-ST7735S: Exit probe\n");
	return 0;

errDevice:
	device_destroy(priv->cls, MKDEV(VS10x3_MAJOR, 0));
errClass:
	class_destroy(priv->cls);
errCdev:
	cdev_del(&priv->cdev);
errRegion:
	unregister_chrdev_region(MKDEV(VS10x3_MAJOR, 0), 1);
errFb:
	vfree(priv->framebuffer);
	printk("Dongle-ST7735S: probe failed %d\n", error);
	return error;
}

// GPIOs and priv are devm: released after this returns
static void st7735s_remove(struct spi_device *spi) {
	struct st7735sPriv *priv = spi_get_drvdata(spi);

	sysfs_remove_group(&spi->dev.kobj, &st7735s_attr_group);
	device_destroy(priv->cls, MKDEV(VS10x3_MAJOR, 0));
	class_destroy(priv->cls);
	cdev_del(&priv->cdev);
	unregister_chrdev_region(MKDEV(VS10x3_MAJOR, 0), 1);
	vfree(priv->framebuffer);
}

static const struct spi_device_id st7735s_id[] = {
	{ "st7735s", 0 },
	{ }
};
MODULE_DEVICE_TABLE(spi, st7735s_id);

static const struct of_device_id st7735s_of[] = {
	{ .compatible = "st7735s", },
	{},
};
MODULE_DEVICE_TABLE(of, st7735s_of);

static struct spi_driver st7735s_driver = {
	.driver = {
		.name = "st7735s",
		.of_match_table = of_match_ptr(st7735s_of),
	},
	.probe = st7735s_probe,
	.remove = st7735s_remove,
	.id_table = st7735s_id,
};

module_spi_driver(st7735s_driver);

MODULE_DESCRIPTION("Driver for ST7735S");
MODULE_AUTHOR("Gregoire Gentil");
MODULE_LICENSE("GPL");
