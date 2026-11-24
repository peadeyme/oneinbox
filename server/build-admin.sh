#!/bin/sh
# Builds the admin panel (admin-ui) into inzo/admin as app.html + assets/.
set -e
cd "$(dirname "$0")/admin-ui"
npx vite build --outDir ../.admin-dist --emptyOutDir
cd ..
rm -f inzo/admin/assets/index-*.js inzo/admin/assets/index-*.css
cp .admin-dist/assets/* inzo/admin/assets/
cp .admin-dist/index.html inzo/admin/app.html
rm -rf .admin-dist
echo "admin panel built"
