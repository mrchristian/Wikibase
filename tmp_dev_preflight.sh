cd /opt/wikibase
echo "== host"; hostname; whoami; date
echo "== git"; sudo git log --oneline -1; sudo git status --porcelain=v1 | head -20; sudo git stash list | head -5
echo "== containers"
DC="sudo docker compose -f docker-compose.yml -f docker-compose.dev.yml"
$DC ps --format "table {{.Name}}\t{{.Status}}"
echo "== disk"; df -h / /var/lib/docker 2>/dev/null | sed -n '1,4p'
echo "== MW"; sudo docker exec wikibase php maintenance/run.php version 2>&1 | head -2
DBPASS=$(sudo grep -E '^DB_PASS=' .env | cut -d= -f2)
echo "== DEV DB counts"
sudo docker exec wikibase-mariadb mysql -u wikibase -p"$DBPASS" my_wiki -N -e "SELECT 'pages',COUNT(*) FROM page; SELECT 'items_ns120',COUNT(*) FROM page WHERE page_namespace=120; SELECT 'images',COUNT(*) FROM image; SELECT 'users',COUNT(*) FROM user; SELECT 'latest_rev',MAX(rev_timestamp) FROM revision;" 2>&1 | grep -v Warning
echo "== DEV media"; sudo docker exec wikibase sh -c "find /var/www/html/images -type f -not -path '*thumb*' | wc -l; du -sh --exclude=thumb /var/www/html/images"
echo "== recent edits on DEV (last 14 days, non-bot)"
sudo docker exec wikibase-mariadb mysql -u wikibase -p"$DBPASS" my_wiki -N -e "SELECT DATE(rc_timestamp), COUNT(*) FROM recentchanges GROUP BY 1 ORDER BY 1 DESC LIMIT 10;" 2>&1 | grep -v Warning
echo "== backups present"; ls -la ~/*.sql 2>/dev/null | tail -5
echo "== local health"; curl -s -o /dev/null -w "wiki:%{http_code}\n" http://127.0.0.1:8080/wiki/Main_Page
echo "== image tags"; sudo docker images --format '{{.Repository}}:{{.Tag}} {{.ID}} {{.CreatedSince}}' | grep -E 'wikibase-climatekg|wdqs-frontend' | head -8
