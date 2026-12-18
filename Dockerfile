ARG ECR_REGISTRY=ecr_registry_not_set

# This image has been built from an image that matches the Lambda Ruby runtime
# MySql binary dependencies have been embedded into the image

FROM public.ecr.aws/lambda/ruby:3.4 AS build

ENV RACK_CONFIG=app/config_mrt.ru
ENV TZ=America/Los_Angeles

RUN dnf clean all && \
    dnf -y update && \
    dnf -y install gcc-c++ make tar patch libyaml-devel mariadb105-devel && \
    dnf clean all

# Add Admin Tool Code to the image
COPY Gemfile* /var/task/

# Bundle dependencies
RUN bundle install

COPY . /var/task
COPY .bundle/config /var/task/.bundle/config
RUN bundle install

FROM public.ecr.aws/lambda/ruby:3.4

ENV RACK_CONFIG=app/config_mrt.ru
ENV TZ=America/Los_Angeles

RUN dnf clean all && \
    dnf -y update && \
    dnf clean all

COPY --from=build /var/task /var/task
