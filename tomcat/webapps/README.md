# Tomcat webapps

Deixa aquí els fitxers `.war` que vulguis desplegar a la plantilla Tomcat
(`compose/templates/tomcat.yml`). El directori es munta en només lectura dins
del contenidor a `/usr/local/tomcat/webapps`.

Exemple:

```bash
cp /ruta/a/la/meva-aplicacio.war /opt/homelab/tomcat/webapps/meva.war
docker compose --profile templates up -d tomcat
```

Per publicar-la, copia `proxy/sites/81-tomcat.caddy.example` a
`proxy/sites/81-tomcat.caddy`, posa el domini real i recarrega Caddy.
Per a un client, crea un servei Tomcat propi amb una xarxa interna pròpia.
