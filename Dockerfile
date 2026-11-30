ARG ECR_REGISTRY=ecr_registry_not_set

# This image has been built from an image that matches the Lambda Ruby runtime
# MySql binary dependencies have been embedded into the image

FROM ${ECR_REGISTRY}/mysql-ruby-lambda

ENV RACK_CONFIG=app/config_mrt.ru
ENV TZ=America/Los_Angeles

RUN dnf clean all && \
    dnf -y update && \
    dnf -y install gcc-c++ make tar patch libyaml-devel && \
    dnf clean all

# Add Admin Tool Code to the image
COPY Gemfile* /var/task/

# Bundle dependencies
RUN bundle install

COPY . /var/task
COPY .bundle/config /var/task/.bundle/config
RUN bundle install

RUN dnf -y remove \
      gcc-c++ gcc make gcc-plugin-annobin annobin-plugin-gcc glibc-devel libxcrypt-devel kernel6.18-headers && \
    dnf clean all
