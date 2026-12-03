mkdir dmg-staging
cp -R "Master Halco Invoice Splitter.app" dmg-staging/
ln -s /Applications dmg-staging/Applications
hdiutil create -volname "Master Halco Invoice Splitter" \
  -srcfolder dmg-staging -ov -format UDZO "Master Halco Invoice Splitter.dmg"
