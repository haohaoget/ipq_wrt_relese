include $(TOPDIR)/rules.mk

PKG_NAME:=homebox
PKG_VERSION:=0.2.0
PKG_RELEASE:=1

PKG_SOURCE:=homebox-$(PKG_VERSION)-linux-amd64-musl.tar.gz
PKG_SOURCE_URL:=https://github.com/XGHeaven/homebox/releases/download/v$(PKG_VERSION)/
PKG_SOURCE_URL_FILE:=homebox-linux-amd64-musl.tar.gz
PKG_HASH:=7ecaf4cf2dc613fef060642bc999acc8b3e8bb93570be83ded1b7f8831eb0184

include $(INCLUDE_DIR)/package.mk

define Package/homebox
  SECTION:=net
  CATEGORY:=Network
  TITLE:=HomeBox local network speed test
  URL:=https://github.com/XGHeaven/homebox
  DEPENDS:=@x86_64
endef

define Package/homebox/conffiles
/etc/config/homebox
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	$(TAR) -xzf $(DL_DIR)/$(PKG_SOURCE) -C $(PKG_BUILD_DIR) homebox-linux-amd64-musl
endef

define Build/Configure
endef

define Build/Compile
endef

define Package/homebox/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/config $(1)/etc/init.d
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/homebox-linux-amd64-musl $(1)/usr/bin/homebox
	$(INSTALL_CONF) ./files/homebox.config $(1)/etc/config/homebox
	$(INSTALL_BIN) ./files/homebox.init $(1)/etc/init.d/homebox
endef

$(eval $(call BuildPackage,homebox))
