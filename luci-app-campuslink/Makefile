# SPDX-License-Identifier: GPL-3.0-only
include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-campuslink
PKG_VERSION:=1.0.0
PKG_RELEASE:=3
PKG_LICENSE:=GPL-3.0-only
PKG_LICENSE_FILES:=LICENSE

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-campuslink
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=CampusLink campus network authentication
  URL:=https://github.com/YaleCheng404/campuslink
  PKGARCH:=all
  DEPENDS:=+luci-base +curl +jsonfilter +jshn +flock +iwinfo
endef

define Package/luci-app-campuslink/description
  Configure Tongji dormitory Dr.COM Portal authentication from LuCI.
endef

define Package/luci-app-campuslink/conffiles
/etc/config/campuslink
endef

define Build/Prepare
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/luci-app-campuslink/install
	$(INSTALL_DIR) $(1)/www
	$(CP) ./root/* $(1)/
	$(CP) ./htdocs/* $(1)/www/
	find $(1) -type d -exec chmod 0755 {} +
	find $(1) -type f -exec chmod 0644 {} +
	chmod 0600 $(1)/etc/config/campuslink
	chmod 0755 $(1)/etc/init.d/campuslink $(1)/usr/sbin/campuslink $(1)/usr/libexec/rpcd/campuslink
endef

define Package/luci-app-campuslink/postinst
#!/bin/sh
[ -z "$${IPKG_INSTROOT}" ] || exit 0
chmod 600 /etc/config/campuslink || exit 1
rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*
/etc/init.d/rpcd reload >/dev/null 2>&1 || /etc/init.d/rpcd restart
endef

define Package/luci-app-campuslink/postrm
#!/bin/sh
[ -z "$${IPKG_INSTROOT}" ] || exit 0
[ "$${PKG_UPGRADE:-0}" != 1 ] || exit 0
rm -f /tmp/luci-indexcache /tmp/luci-indexcache.*
/etc/init.d/rpcd reload >/dev/null 2>&1 || /etc/init.d/rpcd restart
endef

$(eval $(call BuildPackage,luci-app-campuslink))
