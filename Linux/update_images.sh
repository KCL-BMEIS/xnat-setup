#!/usr/bin/env bash


#Check dockerhib for suitable tag
#https://hub.docker.com/_/nginx?tab=tags&page=1
# edit the Dockerfiles to set new base images

echo "Your current XNAT must be running!"
echo "This will repull the base images and build new docker images. If you have changed the XNAT version in xnat.cfg, after you must manually edit docker-compose.yml to use the new XNAT version docker image and restart."
read -p 'This will stop XNAT and rebuild all docker images. Do you wish to continue? y/n ' cont
if [ "$cont" != "y" ]
then
  exit
fi
current_xnat_version=$(docker ps | egrep xnat-web | cut -c13-32 | tr -d '[:space:]')
if [[ "$current_xnat_version" == *xnat* ]]; then
  echo "XNAT image detected: $current_xnat_version"
else
  echo "Error: XNAT not running? No xnat container detected: $current_xnat_version"
  exit 1
fi


linux_dir=$(dirname "$0")
cd $linux_dir
cd ..

install_dir=$(pwd)
dos2unix "$install_dir/xnat.cfg"
source "$install_dir/xnat.cfg"


XNAT1=$(docker ps | egrep xnat-web | cut -c1-12)
if [ ! -f ./xnat/conf1/xnat-conf.properties ] ||  [ ! -f ./xnat/conf1/setenv.sh ]
then
  echo "Setup files do not exist in xnat/conf1 - getting from docker"
  mkdir -p "${xnat_data}/xnat/scripts/setupfiles"
  docker exec "$XNAT1"  /bin/bash -c "cp /data/xnat/home/config/* /data/scripts/setupfiles/"
  docker exec "$XNAT1"  /bin/bash -c "cp /data/xnat/home/config/auth/* /data/scripts/setupfiles/"
  docker exec "$XNAT1"  /bin/bash -c "cp /data/xnat/home/siteConfig.txt /data/scripts/setupfiles/"
  docker exec "$XNAT1"  /bin/bash -c "cp /data/xnat/setup-xnat.sh /data/scripts/setupfiles/"
  docker exec "$XNAT1"  /bin/bash -c "cp /data/xnat/run_tomcat.sh /data/scripts/setupfiles/"
  docker exec "$XNAT1"  /bin/bash -c "cp /usr/local/tomcat/bin/setenv.sh /data/scripts/setupfiles/"
  sed -i '/^datasource.password=.*/c\datasource.password=@PG_PWD@' ${xnat_data}/xnat/scripts/setupfiles/xnat-conf.properties
  cp ${xnat_data}/xnat/scripts/setupfiles/* ./xnat/conf1
fi

if [ "$use_pg_alpine" == true ]
then
  readarray -d " " -t strarr <<< "$(head -1 ./postgres/dockerfile-alpine)"
else
  readarray -d " " -t strarr <<< "$(head -1 ./postgres/dockerfile)"
fi

PG_VERSION="${strarr[1]//[$'\t\r\n ']}"
readarray -d " " -t strarr <<< "$(head -1 ./nginx/dockerfile)"
NGINX_VERSION="${strarr[1]//[$'\t\r\n ']}"

readarray -d " " -t strarr <<< "$(head -1 ./xnat/dockerfile)"
TOMCAT_VERSION="${strarr[1]//[$'\t\r\n ']}"


echo "PG_VERSION: $PG_VERSION, NGINX_VERSION: $NGINX_VERSION TOMCAT_VERSION: $TOMCAT_VERSION"

if [[ $PG_VERSION != *"postgres:"* ]]; then
  echo "Postgres image not detected in Postgres docker file - must be in 1st line of dockerfile!"
  exit
fi
if [[ $NGINX_VERSION != *"nginx:"* ]]; then
  echo "Postgres image not detected in nginx docker file - must be in 1st line of dockerfile!"
  exit
fi
if [[ $TOMCAT_VERSION != *"tomcat:"* ]]; then
  echo "Tomcat base docker image not detected in ./xnat/dockerfile - must be in 1st line of dockerfile!"
  exit
fi


# need to set timezone in docker images to match
timezone=$(cat /etc/timezone)
echo "Timezone: $timezone"




echo "#######Pulling new docker images..."
docker pull "$PG_VERSION"
docker pull "$NGINX_VERSION"
docker pull "$TOMCAT_VERSION"

echo "#########Building new docker images..."
cd postgres
if [ "$use_pg_alpine" == true ]
then
  docker build  --build-arg TIMEZONE=${timezone} -f dockerfile-alpine -t postgres-xnat .
else
  docker build  --build-arg TIMEZONE=${timezone} -t postgres-xnat .
fi

cd ../nginx
docker build   --build-arg TIMEZONE=${timezone}  -t nginx-xnat .

cd ../xnat
docker build --build-arg XNAT_VERSION=${xnat_version}  --build-arg TIMEZONE=${timezone}  -t xnat:"${xnat_version}" .
rc=$?; if [[ $rc != 0 ]]; then echo "could not build XNAT docker image " && exit; fi

cd ../Linux

./restart.sh


#apt update and upgrade run in xnat-web when restarted.


cd ..

