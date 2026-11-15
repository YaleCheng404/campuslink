# SPDX-License-Identifier: GPL-3.0-only
include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-campuslink
PKG_VERSION:=1.0.0
PKG_RELEASE:=2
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
	$(INSTALL_DIR) $(1)/etc/config $(1)/etc/init.d $(1)/etc/hotplug.d/iface
	$(INSTALL_DIR) $(1)/usr/sbin $(1)/usr/libexec/rpcd $(1)/usr/share/rpcd/acl.d $(1)/usr/share/luci/menu.d
	$(INSTALL_DIR) $(1)/www/luci-static/resources/view
	$(INSTALL_CONF) ./root/etc/config/campuslink $(1)/etc/config/campuslink
	$(INSTALL_BIN) ./root/etc/init.d/campuslink $(1)/etc/init.d/campuslink
	$(INSTALL_DATA) ./root/etc/hotplug.d/iface/95-campuslink $(1)/etc/hotplug.d/iface/95-campuslink
	$(INSTALL_BIN) ./root/usr/sbin/campuslink $(1)/usr/sbin/campuslink
	$(INSTALL_BIN) ./root/usr/libexec/rpcd/campuslink $(1)/usr/libexec/rpcd/campuslink
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-campuslink.json $(1)/usr/share/rpcd/acl.d/
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-campuslink.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/campuslink.js $(1)/www/luci-static/resources/view/
endef

define Package/luci-app-campuslink/postinst
#!/bin/sh
[ -z "$${IPKG_INSTROOT}" ] || exit 0
chmod 600 /etc/config/campuslink || exit 1
if /usr/sbin/campuslink legacy-present; then
    echo 'CampusLink: remove the legacy campus-auth scripts to enable the service.' >&2
fi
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
